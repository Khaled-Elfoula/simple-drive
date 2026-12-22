require "test_helper"
require "socket"
require "securerandom"

# Live checks against a real FTP server (pyftpdlib, see README "ftp" backend).
# Skipped with a clear message when no FTP server is listening on
# FTP_HOST:FTP_PORT, so the suite never needs an external service.
class Storage::FtpLiveTest < ActiveSupport::TestCase
  HOST = ENV.fetch("FTP_HOST", "127.0.0.1")
  PORT = Integer(ENV.fetch("FTP_PORT", "2121"))
  USER = ENV.fetch("FTP_USER", "user")
  PASSWORD = ENV.fetch("FTP_PASSWORD", "pass")

  setup do
    skip "FTP server is not running on #{HOST}:#{PORT} — start pyftpdlib (README, 'ftp' backend) to run the live FTP tests" unless self.class.ftp_running?
  end

  def self.ftp_running?
    return @ftp_running if defined?(@ftp_running)

    @ftp_running = begin
      socket = Socket.tcp(HOST, PORT, connect_timeout: 1)
      socket.close
      true
    rescue SystemCallError, SocketError, IOError
      false
    end
  end

  def adapter(password: PASSWORD)
    Storage::FtpAdapter.new(host: HOST, port: PORT, user: USER, password: password)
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

    data = adapter.get(key)
    assert_equal bytes, data
    assert_equal Encoding::ASCII_8BIT, data.encoding
  end

  test "put then get round trips empty bytes" do
    key = SecureRandom.uuid
    adapter.put(key, "")

    assert_equal "", adapter.get(key)
  end

  test "get of an unknown key raises Storage::Error" do
    error = assert_raises(Storage::Error) { adapter.get(SecureRandom.uuid) }

    assert_match(/\Aftp get failed: /, error.message)
  end

  test "a wrong password is rejected by the server" do
    error = assert_raises(Storage::Error) { adapter(password: "wrong-password").put(SecureRandom.uuid, "data") }

    assert_match(/\Aftp put failed: /, error.message)
  end
end
