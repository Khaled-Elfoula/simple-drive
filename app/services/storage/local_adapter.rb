require "fileutils"

module Storage
  class LocalAdapter
    UUID_PATTERN = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/

    def initialize(root = Config.fetch("LOCAL_STORAGE_PATH"))
      @root = File.expand_path(root, Rails.root)
    end

    def put(key, bytes)
      path = path_for(key)
      FileUtils.mkdir_p(File.dirname(path))
      File.binwrite(path, bytes)
    rescue SystemCallError, IOError => e
      raise Storage::Error, "local storage put failed: #{e.message}"
    end

    def get(key)
      File.binread(path_for(key))
    rescue SystemCallError, IOError => e
      raise Storage::Error, "local storage get failed: #{e.message}"
    end

    private

    # Keys are server-generated UUIDs. Refusing anything else guarantees a
    # client-supplied value can never end up in a filesystem path.
    def path_for(key)
      raise Storage::Error, "invalid storage key" unless key.is_a?(String) && key.match?(UUID_PATTERN)

      File.join(@root, key)
    end
  end
end
