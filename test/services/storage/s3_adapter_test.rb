require "test_helper"
require "socket"
require "digest"

class Storage::S3AdapterTest < ActiveSupport::TestCase
  # Minimal HTTP server on 127.0.0.1 that records each request and answers with
  # a canned response, so the adapter is tested over a real socket without any
  # external service.
  class StubS3
    REASONS = { 200 => "OK", 403 => "Forbidden", 404 => "Not Found", 500 => "Internal Server Error" }.freeze

    attr_reader :port

    def initialize(status: 200, body: "")
      @status = status
      @body = body
      @requests = []
      @mutex = Mutex.new
      @server = TCPServer.new("127.0.0.1", 0)
      @port = @server.addr[1]
      @thread = Thread.new { serve }
    end

    def url
      "http://127.0.0.1:#{@port}"
    end

    def requests
      @mutex.synchronize { @requests.dup }
    end

    def stop
      @server.close
      @thread.join(2)
    end

    private

    def serve
      loop do
        client = @server.accept
        request = read_request(client)
        @mutex.synchronize { @requests << request }
        client.write("HTTP/1.1 #{@status} #{REASONS.fetch(@status, "Status")}\r\n" \
                     "Content-Length: #{@body.bytesize}\r\nConnection: close\r\n\r\n")
        client.write(@body)
        client.close
      end
    rescue IOError, SystemCallError
      nil
    end

    def read_request(client)
      request_line = client.gets.to_s.strip
      headers = {}
      while (line = client.gets) && line != "\r\n"
        name, value = line.split(":", 2)
        headers[name.strip.downcase] = value.to_s.strip
      end
      length = headers["content-length"].to_i
      body = length.positive? ? client.read(length) : ""
      { request_line: request_line, headers: headers, body: body.to_s }
    end
  end

  setup do
    @servers = []
  end

  teardown do
    @servers.each(&:stop)
  end

  def stub_s3(status: 200, body: "")
    server = StubS3.new(status: status, body: body)
    @servers << server
    server
  end

  def adapter_for(server, endpoint: nil, secret_key: "SECRET")
    Storage::S3Adapter.new(
      endpoint: endpoint || server.url, bucket: "test-bucket", region: "us-east-1",
      access_key: "AKID", secret_key: secret_key
    )
  end

  test "put sends a PUT to /{bucket}/{key} with the payload" do
    server = stub_s3
    adapter_for(server).put("key-1", "hello")

    request = server.requests.last
    assert_equal "PUT /test-bucket/key-1 HTTP/1.1", request[:request_line]
    assert_equal "hello", request[:body]
  end

  test "put signs the request with the authorization, date and payload hash headers" do
    server = stub_s3
    adapter_for(server).put("key-1", "hello")

    headers = server.requests.last[:headers]
    assert_match(
      %r{\AAWS4-HMAC-SHA256 Credential=AKID/\d{8}/us-east-1/s3/aws4_request,SignedHeaders=content-type;host;x-amz-content-sha256;x-amz-date,Signature=[0-9a-f]{64}\z},
      headers["authorization"]
    )
    assert_equal Digest::SHA256.hexdigest("hello"), headers["x-amz-content-sha256"]
    assert_match(/\A\d{8}T\d{6}Z\z/, headers["x-amz-date"])
    assert_equal "application/octet-stream", headers["content-type"]
  end

  test "put signs the host header including the port" do
    server = stub_s3
    adapter_for(server).put("key-1", "hello")

    assert_equal "127.0.0.1:#{server.port}", server.requests.last[:headers]["host"]
  end

  test "the signature is computed over the request the adapter sent" do
    server = stub_s3
    adapter_for(server).put("key-1", "hello")
    request = server.requests.last
    amz_date = request[:headers]["x-amz-date"]
    now = Time.utc(amz_date[0, 4].to_i, amz_date[4, 2].to_i, amz_date[6, 2].to_i,
                   amz_date[9, 2].to_i, amz_date[11, 2].to_i, amz_date[13, 2].to_i)

    expected = S3::Signer.new(access_key: "AKID", secret_key: "SECRET", region: "us-east-1", service: "s3").sign(
      method: "PUT", host: "127.0.0.1:#{server.port}", path: "/test-bucket/key-1",
      headers: { "content-type" => "application/octet-stream" }, payload: "hello", now: now
    )

    assert_equal expected.headers["authorization"], request[:headers]["authorization"]
  end

  test "get sends a signed GET to /{bucket}/{key} without a content type" do
    server = stub_s3(body: "stored")
    adapter_for(server).get("key-1")

    request = server.requests.last
    assert_equal "GET /test-bucket/key-1 HTTP/1.1", request[:request_line]
    assert_match(/SignedHeaders=host;x-amz-content-sha256;x-amz-date,/, request[:headers]["authorization"])
    assert_nil request[:headers]["content-type"]
    assert_equal Digest::SHA256.hexdigest(""), request[:headers]["x-amz-content-sha256"]
  end

  test "get returns the response body as binary bytes" do
    bytes = "stored \xFF bytes".b
    server = stub_s3(body: bytes)

    data = adapter_for(server).get("key-1")

    assert_equal bytes, data
    assert_equal Encoding::ASCII_8BIT, data.encoding
  end

  test "put raises Storage::Error when the server answers a non-2xx status" do
    server = stub_s3(status: 403)

    error = assert_raises(Storage::Error) { adapter_for(server).put("key-1", "hello") }

    assert_equal "s3 put failed: HTTP 403", error.message
  end

  test "get raises Storage::Error when the server answers a non-2xx status" do
    server = stub_s3(status: 404)

    error = assert_raises(Storage::Error) { adapter_for(server).get("key-1") }

    assert_equal "s3 get failed: HTTP 404", error.message
  end

  test "put raises Storage::Error when the server is unreachable" do
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    server.close
    adapter = Storage::S3Adapter.new(
      endpoint: "http://127.0.0.1:#{port}", bucket: "test-bucket", region: "us-east-1",
      access_key: "AKID", secret_key: "SECRET"
    )

    error = assert_raises(Storage::Error) { adapter.put("key-1", "hello") }

    assert_match(/\As3 put failed: /, error.message)
  end

  test "a path prefix in the endpoint is kept in the object path" do
    server = stub_s3
    adapter_for(server, endpoint: "#{server.url}/storage/").put("key-1", "hello")

    assert_equal "PUT /storage/test-bucket/key-1 HTTP/1.1", server.requests.last[:request_line]
  end

  test "an endpoint that is not an http(s) URL is rejected" do
    error = assert_raises(Storage::Error) do
      Storage::S3Adapter.new(endpoint: "ftp://example.com", bucket: "b", region: "r", access_key: "a", secret_key: "s")
    end

    assert_equal "S3_ENDPOINT must be an http(s) URL", error.message
  end

  test "an endpoint that is not a valid URL is rejected" do
    error = assert_raises(Storage::Error) do
      Storage::S3Adapter.new(endpoint: "not a url", bucket: "b", region: "r", access_key: "a", secret_key: "s")
    end

    assert_equal "S3_ENDPOINT is not a valid URL", error.message
  end
end
