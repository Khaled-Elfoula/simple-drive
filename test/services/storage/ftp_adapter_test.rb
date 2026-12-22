require "test_helper"
require "securerandom"
require "socket"

class Storage::FtpAdapterTest < ActiveSupport::TestCase
  def uuid
    SecureRandom.uuid
  end

  def adapter(host: "127.0.0.1", port: 2121, user: "user", password: "pass")
    Storage::FtpAdapter.new(host: host, port: port, user: user, password: password)
  end

  test "the factory builds the FTP adapter for the ftp backend" do
    previous = %w[FTP_HOST FTP_PORT FTP_USER FTP_PASSWORD].to_h { |key| [key, ENV[key]] }
    ENV["FTP_HOST"] = "localhost"
    ENV["FTP_PORT"] = "2121"
    ENV["FTP_USER"] = "user"
    ENV["FTP_PASSWORD"] = "pass"

    assert_instance_of Storage::FtpAdapter, Storage::Factory.build("ftp")
  ensure
    previous.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  test "put rejects a key that is not a UUID" do
    error = assert_raises(Storage::Error) { adapter.put("not-a-uuid", "hello") }

    assert_equal "invalid storage key", error.message
  end

  test "get rejects a path traversal key" do
    error = assert_raises(Storage::Error) { adapter.get("../../etc/passwd") }

    assert_equal "invalid storage key", error.message
  end

  test "put rejects a key containing a slash" do
    error = assert_raises(Storage::Error) { adapter.put("abc/def", "hello") }

    assert_equal "invalid storage key", error.message
  end

  test "put wraps connection errors in Storage::Error" do
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    server.close

    error = assert_raises(Storage::Error) { adapter(port: port).put(uuid, "hello") }

    assert_match(/\Aftp put failed: /, error.message)
  end

  test "get wraps connection errors in Storage::Error" do
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    server.close

    error = assert_raises(Storage::Error) { adapter(port: port).get(uuid) }

    assert_match(/\Aftp get failed: /, error.message)
  end
end
