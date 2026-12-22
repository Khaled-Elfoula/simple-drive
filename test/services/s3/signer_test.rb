require "test_helper"

class S3::SignerTest < ActiveSupport::TestCase
  ACCESS_KEY = "AKIAIOSFODNN7EXAMPLE"
  SECRET_KEY = "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"
  HOST = "examplebucket.s3.amazonaws.com"
  NOW = Time.utc(2013, 5, 24, 0, 0, 0)

  # Expected values come from the AWS documentation page
  # https://docs.aws.amazon.com/AmazonS3/latest/developerguide/sig-v4-header-based-auth.html
  # (fetched 2026-12-22), section "Examples: Signature Calculations".

  def signer(secret_key: SECRET_KEY)
    S3::Signer.new(access_key: ACCESS_KEY, secret_key: secret_key, region: "us-east-1", service: "s3")
  end

  test "GET Object matches the AWS documentation example" do
    result = signer.sign(
      method: "GET", host: HOST, path: "/test.txt",
      headers: { "Range" => "bytes=0-9" }, payload: "", now: NOW
    )

    assert_equal "7344ae5b7ee6c3e7e6b0fe0640412a37625d1fbfff95c48bbb2dc43964946972",
                 Digest::SHA256.hexdigest(result.canonical_request)
    assert_equal "f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41", result.signature
    assert_equal "AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request," \
                 "SignedHeaders=host;range;x-amz-content-sha256;x-amz-date," \
                 "Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41",
                 result.headers["authorization"]
  end

  test "PUT Object matches the AWS documentation example" do
    result = signer.sign(
      method: "PUT", host: HOST, path: "/test$file.text",
      headers: { "Date" => "Fri, 24 May 2013 00:00:00 GMT", "x-amz-storage-class" => "REDUCED_REDUNDANCY" },
      payload: "Welcome to Amazon S3.", now: NOW
    )

    assert_equal "9e0e90d9c76de8fa5b200d8c849cd5b8dc7a3be3951ddb7f6a76b4158342019d",
                 Digest::SHA256.hexdigest(result.canonical_request)
    assert_equal "98ad721746da40c64f1a55b78f14c238d841ea1380cd77a1b5971af0ece108bd", result.signature
    assert_equal "AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request," \
                 "SignedHeaders=date;host;x-amz-content-sha256;x-amz-date;x-amz-storage-class," \
                 "Signature=98ad721746da40c64f1a55b78f14c238d841ea1380cd77a1b5971af0ece108bd",
                 result.headers["authorization"]
  end

  test "GET Bucket Lifecycle matches the AWS documentation example" do
    result = signer.sign(method: "GET", host: HOST, path: "/", query: { "lifecycle" => nil }, payload: "", now: NOW)

    assert_equal "9766c798316ff2757b517bc739a67f6213b4ab36dd5da2f94eaebf79c77395ca",
                 Digest::SHA256.hexdigest(result.canonical_request)
    assert_equal "fea454ca298b7da1c68078a5d1bdbfbbe0d65c699e0f91ac7a200a0136783543", result.signature
  end

  test "Get Bucket (List Objects) matches the AWS documentation example" do
    result = signer.sign(
      method: "GET", host: HOST, path: "/",
      query: { "max-keys" => "2", "prefix" => "J" }, payload: "", now: NOW
    )

    assert_equal "df57d21db20da04d7fa30298dd4488ba3a2b47ca3a489c74750e0f1e7df1b9b7",
                 Digest::SHA256.hexdigest(result.canonical_request)
    assert_equal "34b48302e7b5fa45bde8084f4b7868a86f0a534bc59db6670ed5711ef69dc6f7", result.signature
  end

  test "string to sign is algorithm, timestamp, scope and the canonical request hash" do
    result = signer.sign(method: "GET", host: HOST, path: "/test.txt",
                         headers: { "Range" => "bytes=0-9" }, payload: "", now: NOW)

    assert_equal "AWS4-HMAC-SHA256\n" \
                 "20130524T000000Z\n" \
                 "20130524/us-east-1/s3/aws4_request\n" \
                 "7344ae5b7ee6c3e7e6b0fe0640412a37625d1fbfff95c48bbb2dc43964946972",
                 result.string_to_sign
  end
  test "canonical request has method, encoded path, query, headers, signed headers and payload hash" do
    result = signer.sign(method: "get", host: HOST, path: "/test.txt", payload: "", now: NOW)

    assert_equal "GET\n" \
                 "/test.txt\n" \
                 "\n" \
                 "host:#{HOST}\n" \
                 "x-amz-content-sha256:#{Digest::SHA256.hexdigest("")}\n" \
                 "x-amz-date:20130524T000000Z\n" \
                 "\n" \
                 "host;x-amz-content-sha256;x-amz-date\n" \
                 "#{Digest::SHA256.hexdigest("")}",
                 result.canonical_request
  end

  test "the payload hash header is the SHA-256 of the payload" do
    result = signer.sign(method: "PUT", host: HOST, path: "/bucket/key", payload: "hello", now: NOW)

    assert_equal Digest::SHA256.hexdigest("hello"), result.headers["x-amz-content-sha256"]
  end

  test "the empty payload uses the SHA-256 of the empty string" do
    result = signer.sign(method: "GET", host: HOST, path: "/bucket/key", payload: "", now: NOW)

    assert_equal "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
                 result.headers["x-amz-content-sha256"]
  end

  test "headers returned to send are the host, the date, the payload hash and the authorization" do
    result = signer.sign(method: "GET", host: HOST, path: "/bucket/key", payload: "", now: NOW)

    assert_equal %w[authorization host x-amz-content-sha256 x-amz-date], result.headers.keys.sort
    assert_equal HOST, result.headers["host"]
    assert_equal "20130524T000000Z", result.headers["x-amz-date"]
  end

  test "object keys keep slashes and encode every other reserved byte" do
    result = signer.sign(method: "GET", host: HOST, path: "/bucket/a b/c+d~e", payload: "", now: NOW)

    assert_equal "/bucket/a%20b/c%2Bd~e", result.canonical_request.split("\n")[1]
  end

  test "query parameters are encoded, sorted by name and an empty value has no equals sign" do
    result = signer.sign(
      method: "GET", host: HOST, path: "/",
      query: { "prefix" => "a b", "max-keys" => "2", "lifecycle" => nil }, payload: "", now: NOW
    )

    assert_equal "lifecycle=&max-keys=2&prefix=a%20b", result.canonical_request.split("\n")[2]
  end

  test "header names are lowercased and whitespace in values is collapsed" do
    result = signer.sign(
      method: "GET", host: HOST, path: "/bucket/key",
      headers: { "X-Custom" => "  a   b  " }, payload: "", now: NOW
    )

    assert_includes result.canonical_request, "x-custom:a b\n"
    assert_includes result.canonical_request, "host;x-amz-content-sha256;x-amz-date;x-custom\n"
  end

  test "the same input and timestamp sign to the same signature" do
    first = signer.sign(method: "GET", host: HOST, path: "/bucket/key", payload: "", now: NOW)
    second = signer.sign(method: "GET", host: HOST, path: "/bucket/key", payload: "", now: NOW)

    assert_equal first.signature, second.signature
  end

  test "a different secret key produces a different signature" do
    other = signer(secret_key: "another-secret").sign(method: "GET", host: HOST, path: "/bucket/key", payload: "", now: NOW)

    refute_equal signer.sign(method: "GET", host: HOST, path: "/bucket/key", payload: "", now: NOW).signature, other.signature
  end

  test "the timestamp is part of the signature" do
    later = signer.sign(method: "GET", host: HOST, path: "/bucket/key", payload: "", now: NOW + 1)

    refute_equal signer.sign(method: "GET", host: HOST, path: "/bucket/key", payload: "", now: NOW).signature, later.signature
  end
end
