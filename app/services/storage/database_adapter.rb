module Storage
  class DatabaseAdapter
    def put(key, bytes)
      BlobContent.create!(storage_key: key, data: bytes)
    rescue ActiveRecord::ActiveRecordError => e
      raise Storage::Error, "database storage put failed: #{e.message}"
    end

    def get(key)
      content = BlobContent.find_by(storage_key: key)
      raise Storage::Error, "database storage get failed: content not found" if content.nil?

      content.data
    rescue ActiveRecord::ActiveRecordError => e
      raise Storage::Error, "database storage get failed: #{e.message}"
    end
  end
end
