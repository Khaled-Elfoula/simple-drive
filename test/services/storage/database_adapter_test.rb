require "test_helper"
require "securerandom"

class Storage::DatabaseAdapterTest < ActiveSupport::TestCase
  setup do
    @adapter = Storage::DatabaseAdapter.new
  end

  def uuid
    SecureRandom.uuid
  end

  test "put then get returns the same bytes" do
    key = uuid
    @adapter.put(key, "hello")

    assert_equal "hello", @adapter.get(key)
  end

  test "put stores the bytes in a blob_contents row under the key" do
    key = uuid
    @adapter.put(key, "hello")

    assert_equal 1, BlobContent.where(storage_key: key).count
    assert_equal "hello", BlobContent.find_by(storage_key: key).data
  end

  test "get returns the stored bytes unchanged for every byte value" do
    key = uuid
    bytes = (0..255).to_a.pack("C*")
    @adapter.put(key, bytes)

    data = @adapter.get(key)
    assert_equal bytes, data
    assert_equal Encoding::ASCII_8BIT, data.encoding
  end

  test "get of an unknown key raises Storage::Error" do
    error = assert_raises(Storage::Error) { @adapter.get(uuid) }

    assert_equal "database storage get failed: content not found", error.message
  end

  test "put with an already used key raises Storage::Error and keeps the stored bytes" do
    key = uuid
    @adapter.put(key, "first")

    error = assert_raises(Storage::Error) { @adapter.put(key, "second") }

    assert_match(/database storage put failed/, error.message)
    assert_equal "first", @adapter.get(key)
  end

  test "each key is stored in its own row" do
    first = uuid
    second = uuid
    @adapter.put(first, "one")
    @adapter.put(second, "two")

    assert_equal "one", @adapter.get(first)
    assert_equal "two", @adapter.get(second)
    assert_equal 2, BlobContent.where(storage_key: [first, second]).count
  end
end
