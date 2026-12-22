require "net/ftp"
require "stringio"

module Storage
  # Stores blobs on an FTP server using Net::FTP in binary, passive mode.
  class FtpAdapter
    UUID_PATTERN = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 30
    BLOCKSIZE = 16 * 1024

    def initialize(
      host: Config.fetch("FTP_HOST"),
      port: Config.fetch("FTP_PORT"),
      user: Config.fetch("FTP_USER"),
      password: Config.fetch("FTP_PASSWORD")
    )
      @host = host
      @port = Config.integer("FTP_PORT", port)
      @user = user
      @password = password
    end

    def put(key, bytes)
      name = remote_name(key)
      with_connection do |ftp|
        ftp.storbinary("STOR #{name}", StringIO.new(bytes.to_s), BLOCKSIZE)
      end
      nil
    rescue Storage::Error
      raise
    rescue Net::FTPError, SocketError, SystemCallError, IOError, Timeout::Error => e
      raise Storage::Error, "ftp put failed: #{e.class}: #{e.message}"
    end

    def get(key)
      name = remote_name(key)
      data = +"".b
      with_connection do |ftp|
        ftp.retrbinary("RETR #{name}", BLOCKSIZE) { |chunk| data << chunk }
      end
      data
    rescue Storage::Error
      raise
    rescue Net::FTPError, SocketError, SystemCallError, IOError, Timeout::Error => e
      raise Storage::Error, "ftp get failed: #{e.class}: #{e.message}"
    end

    private

    def with_connection
      ftp = Net::FTP.new
      ftp.open_timeout = OPEN_TIMEOUT
      ftp.read_timeout = READ_TIMEOUT
      # Passive and binary mode are Net::FTP defaults; set them explicitly
      # so the adapter does not depend on those defaults.
      ftp.passive = true
      ftp.binary = true
      ftp.connect(@host, @port)
      ftp.login(@user, @password)
      yield ftp
    ensure
      close_connection(ftp) if ftp
    end

    def close_connection(ftp)
      # QUIT lets the server close the control socket right away; without it
      # Net::FTP#close waits out its read timeout before giving up.
      ftp.quit
    rescue Net::FTPError, IOError, SystemCallError, Timeout::Error
      nil
    ensure
      ftp.close
    end

    # Keys are server-generated UUIDs. Refusing anything else keeps client
    # input out of the FTP command line (no path traversal or command injection).
    def remote_name(key)
      raise Storage::Error, "invalid storage key" unless key.is_a?(String) && key.match?(UUID_PATTERN)

      key
    end
  end
end
