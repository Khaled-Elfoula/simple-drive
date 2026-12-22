require "test_helper"
require "tmpdir"
require "securerandom"

class Storage::LocalAdapterTest < ActiveSupport::TestCase
  setup do
    @root = Dir.mktmpdir("local-adapter-test")
    @adapter = Storage::LocalAdapter.new(@root)
  end

  teardown do
    FileUtils.remove_entry(@root) if Dir.exist?(@root)
  end

  def uuid
    SecureRandom.uuid
  end

  test "put then get returns the same bytes" do
    key = uuid
    @adapter.put(key, "hello")

    assert_equal "hello", @adapter.get(key)
  end

  test "get returns the stored bytes unchanged for every byte value" do
    key = uuid
    bytes = (0..255).to_a.pack("C*")
    @adapter.put(key, bytes)

    data = @adapter.get(key)
    assert_equal bytes, data
    assert_equal Encoding::ASCII_8BIT, data.encoding
  end

  test "put stores the bytes in a file named after the key" do
    key = uuid
    @adapter.put(key, "hello")

    assert_equal "hello", File.binread(File.join(@root, key))
  end

  test "get of an unknown key raises Storage::Error" do
    error = assert_raises(Storage::Error) { @adapter.get(uuid) }

    assert_match(/local storage get failed/, error.message)
  end

  test "put creates the root directory when it does not exist yet" do
    root = File.join(@root, "nested", "blobs")
    adapter = Storage::LocalAdapter.new(root)
    key = uuid

    adapter.put(key, "hello")

    assert_equal "hello", adapter.get(key)
  end

  test "put rejects a key that is not a UUID and writes nothing" do
    error = assert_raises(Storage::Error) { @adapter.put("not-a-uuid", "hello") }

    assert_equal "invalid storage key", error.message
    assert_empty Dir.glob(File.join(@root, "**", "*"), File::FNM_DOTMATCH).reject { |path| File.basename(path) == "." }
  end

  test "get rejects a path traversal key" do
    error = assert_raises(Storage::Error) { @adapter.get("../../etc/passwd") }

    assert_equal "invalid storage key", error.message
  end

  test "put rejects a key containing a slash" do
    error = assert_raises(Storage::Error) { @adapter.put("abc/def", "hello") }

    assert_equal "invalid storage key", error.message
  end

  test "put wraps filesystem errors in Storage::Error" do
    blocker = File.join(@root, "blocker")
    File.write(blocker, "")
    adapter = Storage::LocalAdapter.new(blocker)

    error = assert_raises(Storage::Error) { adapter.put(uuid, "hello") }

    assert_match(/local storage put failed/, error.message)
  end
end
