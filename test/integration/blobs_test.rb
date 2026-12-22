require "test_helper"
require "erb"
require "tmpdir"
require "base64"
require "securerandom"

class BlobsTest < ActionDispatch::IntegrationTest
  TOKEN = "integration-test-token"

  setup do
    @previous_env = %w[API_TOKEN STORAGE_BACKEND LOCAL_STORAGE_PATH].to_h { |key| [key, ENV[key]] }
    ENV["API_TOKEN"] = TOKEN
    ENV["STORAGE_BACKEND"] = "local"
    @storage_dir = Dir.mktmpdir("blobs-test")
    ENV["LOCAL_STORAGE_PATH"] = @storage_dir
  end

  teardown do
    @previous_env.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    FileUtils.remove_entry(@storage_dir) if Dir.exist?(@storage_dir)
  end

  def auth(token = TOKEN)
    { "Authorization" => "Bearer #{token}" }
  end

  def upload_raw(body, headers: auth)
    post "/v1/blobs", params: body, headers: headers.merge("Content-Type" => "application/json")
  end

  def upload(id, data, headers: auth)
    upload_raw({ id: id, data: data }.to_json, headers: headers)
  end

  def download(id, headers: auth)
    get "/v1/blobs/#{ERB::Util.url_encode(id)}", headers: headers
  end

  def json
    response.parsed_body
  end

  def with_env(overrides)
    previous = overrides.keys.to_h { |key| [key, ENV[key]] }
    overrides.each { |key, value| ENV[key] = value }
    yield
  ensure
    previous.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  # --- authentication -------------------------------------------------------

  test "POST without a token returns 401" do
    post "/v1/blobs", params: { id: "a", data: "" }.to_json, headers: { "Content-Type" => "application/json" }

    assert_response :unauthorized
    assert_equal({ "error" => "Unauthorized" }, json)
  end

  test "GET without a token returns 401" do
    get "/v1/blobs/some-id"

    assert_response :unauthorized
    assert_equal({ "error" => "Unauthorized" }, json)
  end

  test "POST with a wrong token returns 401" do
    upload_raw({ id: "a", data: "" }.to_json, headers: auth("wrong-token"))

    assert_response :unauthorized
    assert_equal({ "error" => "Unauthorized" }, json)
  end

  test "GET with a wrong token returns 401" do
    download("some-id", headers: auth("wrong-token"))

    assert_response :unauthorized
    assert_equal({ "error" => "Unauthorized" }, json)
  end

  test "a non-Bearer scheme returns 401" do
    download("some-id", headers: { "Authorization" => "Basic #{TOKEN}" })

    assert_response :unauthorized
  end

  test "a valid token passes authentication" do
    download("some-id")

    assert_response :not_found
    assert_equal({ "error" => "blob not found" }, json)
  end

  test "the health check is public" do
    get "/up"

    assert_response :success
  end

  # --- POST /v1/blobs ------------------------------------------------------

  test "uploading a blob returns 201 with id, size and created_at" do
    upload("hello.txt", Base64.strict_encode64("hello world"))

    assert_response :created
    assert_equal %w[created_at id size], json.keys.sort
    assert_equal "hello.txt", json["id"]
    assert_equal "11", json["size"]
    assert_match(/\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z\z/, json["created_at"])
  end

  test "the stored size is an integer in the database and a string in the JSON" do
    upload("hello.txt", Base64.strict_encode64("hello world"))

    assert_equal 11, Blob.find_by(blob_id: "hello.txt").size
    assert_equal "11", json["size"]
  end

  test "uploading empty data stores a zero-size blob" do
    upload("empty.txt", "")

    assert_response :created
    assert_equal "0", json["size"]
    download("empty.txt")
    assert_response :success
    assert_equal "", json["data"]
  end

  test "an empty body returns 400" do
    upload_raw("")

    assert_response :bad_request
    assert_equal({ "error" => "invalid JSON" }, json)
  end

  test "an invalid JSON body returns 400" do
    upload_raw("{not json")

    assert_response :bad_request
    assert_equal({ "error" => "invalid JSON" }, json)
  end

  test "a JSON array body returns 400" do
    upload_raw("[1, 2, 3]")

    assert_response :bad_request
    assert_equal({ "error" => "body must be a JSON object" }, json)
  end

  test "a missing id returns 400" do
    upload_raw({ data: "" }.to_json)

    assert_response :bad_request
    assert_equal({ "error" => "id is required" }, json)
  end

  test "a missing data field returns 400" do
    upload_raw({ id: "a" }.to_json)

    assert_response :bad_request
    assert_equal({ "error" => "data is required" }, json)
  end

  test "a non-string id returns 400" do
    upload_raw({ id: 123, data: "" }.to_json)

    assert_response :bad_request
    assert_equal({ "error" => "id must be a string" }, json)
  end

  test "a non-string data field returns 400" do
    upload_raw({ id: "a", data: 123 }.to_json)

    assert_response :bad_request
    assert_equal({ "error" => "data must be a string" }, json)
  end

  test "an empty id returns 400" do
    upload("", "")

    assert_response :bad_request
    assert_equal({ "error" => "id must not be empty" }, json)
  end

  test "invalid base64 data returns 400" do
    upload("a", "not base64!")

    assert_response :bad_request
    assert_equal({ "error" => "data must be strict base64" }, json)
  end

  test "base64 data with whitespace returns 400" do
    upload("a", "aGVs\nbG8=")

    assert_response :bad_request
    assert_equal({ "error" => "data must be strict base64" }, json)
  end

  test "a body with invalid UTF-8 bytes returns 400" do
    upload_raw("{\"id\":\"a\",\"data\":\"\xFF\"}".b)

    assert_response :bad_request
    assert_equal({ "error" => "invalid request body" }, json)
  end

  test "a duplicate id returns 409 and keeps the original data" do
    upload("dup.txt", Base64.strict_encode64("first"))
    assert_response :created

    upload("dup.txt", Base64.strict_encode64("second"))

    assert_response :conflict
    assert_equal({ "error" => "a blob with this id already exists" }, json)
    download("dup.txt")
    assert_equal Base64.strict_encode64("first"), json["data"]
  end

  test "a storage failure on upload returns 502 and saves no metadata row" do
    blocker = File.join(@storage_dir, "blocker")
    File.write(blocker, "")
    with_env("LOCAL_STORAGE_PATH" => File.join(blocker, "blobs")) do
      upload("a", Base64.strict_encode64("hello"))
    end

    assert_response :bad_gateway
    assert_equal({ "error" => "storage backend failed" }, json)
    assert_equal 0, Blob.count
  end

  # --- GET /v1/blobs/*id ---------------------------------------------------

  test "downloading a blob returns 200 with id, data, size and created_at" do
    upload("hello.txt", Base64.strict_encode64("hello world"))

    download("hello.txt")

    assert_response :success
    assert_equal %w[created_at data id size], json.keys.sort
    assert_equal "hello.txt", json["id"]
    assert_equal Base64.strict_encode64("hello world"), json["data"]
    assert_equal "hello world", Base64.strict_decode64(json["data"])
    assert_equal "11", json["size"]
    assert_match(/\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z\z/, json["created_at"])
  end

  test "an unknown id returns 404" do
    download("does-not-exist")

    assert_response :not_found
    assert_equal({ "error" => "blob not found" }, json)
  end

  test "an id with slashes, dots and spaces is found" do
    id = "docs/2026/report v1.2.pdf"
    upload(id, Base64.strict_encode64("pdf"))

    download(id)

    assert_response :success
    assert_equal id, json["id"]
    assert_equal "pdf", Base64.strict_decode64(json["data"])
  end

  test "a missing local file returns 502" do
    upload("gone.txt", Base64.strict_encode64("hello"))
    blob = Blob.find_by(blob_id: "gone.txt")
    File.delete(File.join(@storage_dir, blob.storage_key))

    download("gone.txt")

    assert_response :bad_gateway
    assert_equal({ "error" => "storage backend failed" }, json)
  end

  test "a missing database content row returns 502" do
    with_env("STORAGE_BACKEND" => "database") do
      upload("gone.txt", Base64.strict_encode64("hello"))
    end
    BlobContent.delete_all

    download("gone.txt")

    assert_response :bad_gateway
    assert_equal({ "error" => "storage backend failed" }, json)
  end

  # --- storage backends -----------------------------------------------------

  test "upload and download round trip through the database backend" do
    with_env("STORAGE_BACKEND" => "database") do
      upload("db.txt", Base64.strict_encode64("in the database"))
      assert_response :created

      download("db.txt")
    end

    assert_response :success
    assert_equal Base64.strict_encode64("in the database"), json["data"]
    assert_equal "database", Blob.find_by(blob_id: "db.txt").backend
    assert_equal 1, BlobContent.count
  end

  test "the blob row records the backend that stored it" do
    upload("local.txt", Base64.strict_encode64("hello"))

    assert_equal "local", Blob.find_by(blob_id: "local.txt").backend
    assert_equal 0, BlobContent.count
  end

  test "download uses the backend recorded on the blob row, not the current setting" do
    upload("local.txt", Base64.strict_encode64("hello"))

    with_env("STORAGE_BACKEND" => "database") { download("local.txt") }

    assert_response :success
    assert_equal Base64.strict_encode64("hello"), json["data"]
  end

  test "download returns 502 JSON when the blob's local backend is no longer configured" do
    upload("local.txt", Base64.strict_encode64("hello"))

    with_env("STORAGE_BACKEND" => "database", "LOCAL_STORAGE_PATH" => nil) { download("local.txt") }

    assert_response :bad_gateway
    assert_equal({ "error" => "storage backend failed" }, json)
  end

  test "download returns 502 JSON when an S3 setting is missing for an old s3 blob" do
    Blob.create!(blob_id: "s3.txt", storage_key: SecureRandom.uuid, backend: "s3", size: 5)

    with_env("S3_ENDPOINT" => "http://localhost:8333", "S3_BUCKET" => "b", "S3_REGION" => "us-east-1",
             "S3_ACCESS_KEY_ID" => "a", "S3_SECRET_ACCESS_KEY" => nil) { download("s3.txt") }

    assert_response :bad_gateway
    assert_equal({ "error" => "storage backend failed" }, json)
  end

  test "download returns 502 JSON when the S3 endpoint is invalid for an old s3 blob" do
    Blob.create!(blob_id: "s3.txt", storage_key: SecureRandom.uuid, backend: "s3", size: 5)

    with_env("S3_ENDPOINT" => "not a url", "S3_BUCKET" => "b", "S3_REGION" => "us-east-1",
             "S3_ACCESS_KEY_ID" => "a", "S3_SECRET_ACCESS_KEY" => "s") { download("s3.txt") }

    assert_response :bad_gateway
    assert_equal({ "error" => "storage backend failed" }, json)
  end

  # --- routing --------------------------------------------------------------

  test "an unknown /v1 path returns 404 JSON" do
    get "/v1/nope", headers: auth

    assert_response :not_found
    assert_equal({ "error" => "not found" }, json)
  end

  test "a wrong method returns 404 JSON" do
    put "/v1/blobs/some-id", headers: auth

    assert_response :not_found
    assert_equal({ "error" => "not found" }, json)
  end

  test "an unknown /v1 path still requires a token" do
    get "/v1/nope"

    assert_response :unauthorized
    assert_equal({ "error" => "Unauthorized" }, json)
  end
end
