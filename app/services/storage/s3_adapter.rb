require "net/http"
require "uri"

module Storage
  # Stores objects on an S3-compatible service (e.g. SeaweedFS) using path-style
  # URLs: {endpoint}/{bucket}/{key}. Requests are signed with S3::Signer.
  class S3Adapter
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 30
    WRITE_TIMEOUT = 30

    def initialize(
      endpoint: ENV.fetch("S3_ENDPOINT"),
      bucket: ENV.fetch("S3_BUCKET"),
      region: ENV.fetch("S3_REGION"),
      access_key: ENV.fetch("S3_ACCESS_KEY_ID"),
      secret_key: ENV.fetch("S3_SECRET_ACCESS_KEY")
    )
      @endpoint = parse_endpoint(endpoint)
      @bucket = bucket
      @signer = S3::Signer.new(access_key: access_key, secret_key: secret_key, region: region, service: "s3")
    end

    def put(key, bytes)
      response = perform(Net::HTTP::Put, object_path(key), body: bytes.to_s)
      ensure_success!(response, "put")
      nil
    end

    def get(key)
      response = perform(Net::HTTP::Get, object_path(key))
      ensure_success!(response, "get")
      response.body.to_s.b
    end

    private

    def parse_endpoint(endpoint)
      uri = URI.parse(endpoint.to_s)
      raise Storage::Error, "S3_ENDPOINT must be an http(s) URL" unless uri.is_a?(URI::HTTP) && uri.host

      uri
    rescue URI::InvalidURIError
      raise Storage::Error, "S3_ENDPOINT is not a valid URL"
    end

    def object_path(key)
      base = @endpoint.path.to_s.sub(%r{/+\z}, "")
      "#{base}/#{@bucket}/#{key}"
    end

    def perform(request_class, path, body: nil)
      uri = @endpoint.dup
      uri.path = path
      uri.query = nil

      request = request_class.new(uri)
      headers = body ? { "content-type" => "application/octet-stream" } : {}
      signed = @signer.sign(
        method: request.method,
        host: host_header(uri),
        path: path,
        headers: headers,
        payload: body.to_s
      )
      signed.headers.each { |name, value| request[name] = value }
      request.body = body if body

      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT
      http.write_timeout = WRITE_TIMEOUT
      http.start { |connection| connection.request(request) }
    rescue Storage::Error
      raise
    rescue Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError,
           Net::HTTPBadResponse, Net::ProtocolError => e
      raise Storage::Error, "s3 #{request_class::METHOD.downcase} failed: #{e.class}: #{e.message}"
    end

    def ensure_success!(response, action)
      return if response.is_a?(Net::HTTPSuccess)

      raise Storage::Error, "s3 #{action} failed: HTTP #{response.code}"
    end

    def host_header(uri)
      uri.port == uri.default_port ? uri.host : "#{uri.host}:#{uri.port}"
    end
  end
end
