require "test_helper"
require "stringio"

class Storage::ConfigTest < ActiveSupport::TestCase
  def with_env(overrides)
    previous = overrides.keys.to_h { |key| [key, ENV[key]] }
    overrides.each { |key, value| ENV[key] = value }
    yield
  ensure
    previous.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  test "fetch returns the value when the variable is set" do
    with_env("LOCAL_STORAGE_PATH" => "/tmp/blobs") do
      assert_equal "/tmp/blobs", Storage::Config.fetch("LOCAL_STORAGE_PATH")
    end
  end

  test "fetch raises Storage::Error naming the variable when it is missing" do
    with_env("S3_SECRET_ACCESS_KEY" => nil) do
      error = assert_raises(Storage::Error) { Storage::Config.fetch("S3_SECRET_ACCESS_KEY") }

      assert_equal "S3_SECRET_ACCESS_KEY is not set", error.message
    end
  end

  test "fetch treats a blank value as missing" do
    with_env("LOCAL_STORAGE_PATH" => "   ") do
      error = assert_raises(Storage::Error) { Storage::Config.fetch("LOCAL_STORAGE_PATH") }

      assert_equal "LOCAL_STORAGE_PATH is not set", error.message
    end
  end

  test "fetch_integer parses a numeric value" do
    with_env("FTP_PORT" => "2121") do
      assert_equal 2121, Storage::Config.fetch_integer("FTP_PORT")
    end
  end

  test "fetch_integer raises Storage::Error naming the variable when it is not a number" do
    with_env("FTP_PORT" => "abc") do
      error = assert_raises(Storage::Error) { Storage::Config.fetch_integer("FTP_PORT") }

      assert_equal "FTP_PORT must be a number", error.message
    end
  end

  test "configuration errors log the variable name but not its value" do
    with_env("FTP_PORT" => "not-a-port-value") do
      log = StringIO.new
      previous_logger = Rails.logger
      Rails.logger = ActiveSupport::TaggedLogging.new(Logger.new(log))
      begin
        assert_raises(Storage::Error) { Storage::Config.fetch_integer("FTP_PORT") }
      ensure
        Rails.logger = previous_logger
      end

      assert_match(/FTP_PORT/, log.string)
      refute_match(/not-a-port-value/, log.string)
    end
  end
end
