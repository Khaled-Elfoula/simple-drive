require "test_helper"
require "socket"
require "securerandom"

# Live checks against a real S3-compatible server (SeaweedFS, see README "s3"
# backend). Skipped with a clear message when SeaweedFS is not running on
# S3_ENDPOINT, so the suite never needs an external service.
class Storage::S3LiveTest < ActiveSupport::TestCase
  ENDPOINT = ENV.fetch("S3_ENDPOINT", "http://localhost:8333")
  BUCKET = ENV.fetch("S3_BUCKET", "simple-drive")
  REGION = ENV.fetch("S3_REGION", "us-east-1")
  ACCESS_KEY = ENV.fetch("S3_ACCESS_KEY_ID", "admin")
  SECRET_KEY = ENV.fetch("S3_SECRET_ACCESS_KEY", "secret")

  setup do
    skip "SeaweedFS is not running on #{ENDPOINT} — start it (README, 's3' backend) to run the live S3 tests" unless self.class.seaweed_running?
  end

  def self.seaweed_running?
    return @seaweed_running if defined?(@seaweed_running)

    @seaweed_running = begin
      uri = URI.parse(ENDPOINT)
      socket = Socket.tcp(uri.host, uri.port, connect_timeout: 1)
      socket.close
      true
    rescue SystemCallError, SocketError, IOError
      false
    end
  end

  def adapter(secret_key: SECRET_KEY)
    Storage::S3Adapter.new(endpoint: ENDPOINT, bucket: BUCKET, region: REGION,
                           access_key: ACCESS_KEY, secret_key: secret_key)
  end

  test "put then get returns the same bytes" do
    key = SecureRandom.uuid
    adapter.put(key, "hello from the test suite")

    assert_equal "hello from the test suite", adapter.get(key)
  end

  test "get returns the stored bytes unchanged for every byte value" do
    key = SecureRandom.uuid
    bytes = (0..255).to_a.pack("C*")
    adapter.put(key, bytes)

    assert_equal bytes, adapter.get(key)
  end

  test "get of an unknown key raises Storage::Error" do
    error = assert_raises(Storage::Error) { adapter.get(SecureRandom.uuid) }

    assert_match(/\As3 get failed: HTTP 404/, error.message)
  end

  test "a wrong secret key is rejected by the server" do
    error = assert_raises(Storage::Error) { adapter(secret_key: "wrong-secret").put(SecureRandom.uuid, "data") }

    assert_match(/\As3 put failed: HTTP 403/, error.message)
  end
end
