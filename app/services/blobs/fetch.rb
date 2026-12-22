require "base64"

module Blobs
  # Looks up the metadata row, then reads the bytes from the row's own backend.
  class Fetch
    class NotFound < StandardError; end

    Result = Struct.new(:blob, :data, keyword_init: true)

    def self.call(id)
      new.call(id)
    end

    def call(id)
      blob = Blob.find_by(blob_id: id)
      raise NotFound if blob.nil?

      bytes = Storage::Factory.build(blob.backend).get(blob.storage_key)
      Result.new(blob: blob, data: Base64.strict_encode64(bytes))
    end
  end
end
