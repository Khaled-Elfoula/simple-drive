require "test_helper"

class Storage::FactoryTest < ActiveSupport::TestCase
  def with_env(overrides)
    previous = overrides.keys.to_h { |key| [key, ENV[key]] }
    overrides.each { |key, value| ENV[key] = value }
    yield
  ensure
    previous.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  test "build raises Storage::Error naming LOCAL_STORAGE_PATH when it is missing" do
    with_env("LOCAL_STORAGE_PATH" => nil) do
      error = assert_raises(Storage::Error) { Storage::Factory.build("local") }

      assert_equal "LOCAL_STORAGE_PATH is not set", error.message
    end
  end

  test "build raises Storage::Error naming the missing S3 variable" do
    with_env("S3_ENDPOINT" => "http://localhost:8333", "S3_BUCKET" => "b", "S3_REGION" => "us-east-1",
             "S3_ACCESS_KEY_ID" => "a", "S3_SECRET_ACCESS_KEY" => nil) do
      error = assert_raises(Storage::Error) { Storage::Factory.build("s3") }

      assert_equal "S3_SECRET_ACCESS_KEY is not set", error.message
    end
  end

  test "build raises Storage::Error naming FTP_PORT when it is not a number" do
    with_env("FTP_HOST" => "127.0.0.1", "FTP_PORT" => "abc", "FTP_USER" => "u", "FTP_PASSWORD" => "p") do
      error = assert_raises(Storage::Error) { Storage::Factory.build("ftp") }

      assert_equal "FTP_PORT must be a number", error.message
    end
  end

  test "build raises Storage::Error for an unknown backend" do
    error = assert_raises(Storage::Error) { Storage::Factory.build("locl") }

    assert_equal "unknown storage backend: locl", error.message
  end
end
