require "test_helper"

class StorageInitializerTest < ActiveSupport::TestCase
  INITIALIZER = Rails.root.join("config/initializers/storage.rb").to_s

  def with_env(overrides)
    previous = overrides.keys.to_h { |key| [key, ENV[key]] }
    overrides.each { |key, value| ENV[key] = value }
    yield
  ensure
    previous.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  def load_initializer
    load INITIALIZER
  end

  test "an unknown STORAGE_BACKEND fails at startup" do
    error = assert_raises(RuntimeError) do
      with_env("STORAGE_BACKEND" => "locl") { load_initializer }
    end

    assert_match(/STORAGE_BACKEND is invalid/, error.message)
  end

  test "a non-numeric FTP_PORT fails at startup" do
    error = assert_raises(RuntimeError) do
      with_env("STORAGE_BACKEND" => "ftp", "FTP_HOST" => "127.0.0.1", "FTP_PORT" => "abc",
               "FTP_USER" => "user", "FTP_PASSWORD" => "pass") { load_initializer }
    end

    assert_match(/FTP_PORT must be a number/, error.message)
  end

  test "a numeric FTP_PORT passes the startup check" do
    with_env("STORAGE_BACKEND" => "ftp", "FTP_HOST" => "127.0.0.1", "FTP_PORT" => "2121",
             "FTP_USER" => "user", "FTP_PASSWORD" => "pass") { load_initializer }

    assert true
  end

  test "STORAGE_BACKEND=database does not require LOCAL_STORAGE_PATH" do
    with_env("STORAGE_BACKEND" => "database", "LOCAL_STORAGE_PATH" => nil) { load_initializer }

    assert true
  end
end
