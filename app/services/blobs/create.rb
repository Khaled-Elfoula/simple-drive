require "base64"
require "securerandom"

module Blobs
  # Validates the upload, refuses duplicates, stores the bytes, then saves metadata.
  class Create
    class InvalidInput < StandardError; end
    class Duplicate < StandardError; end

    def self.call(raw_body)
      new.call(raw_body)
    end

    def call(raw_body)
      payload = parse_body(raw_body)
      id = string_field(payload, "id")
      data = string_field(payload, "data")
      raise InvalidInput, "id must not be empty" if id.empty?

      bytes = decode_base64(data)
      raise Duplicate if Blob.exists?(blob_id: id)

      backend = ENV.fetch("STORAGE_BACKEND", "local")
      storage_key = SecureRandom.uuid
      Storage::Factory.build(backend).put(storage_key, bytes)

      Blob.create!(blob_id: id, storage_key: storage_key, backend: backend, size: bytes.bytesize)
    rescue ActiveRecord::RecordNotUnique
      raise Duplicate
    end

    private

    def parse_body(raw_body)
      payload = JSON.parse(raw_body.to_s)
      raise InvalidInput, "body must be a JSON object" unless payload.is_a?(Hash)

      payload
    rescue JSON::ParserError
      raise InvalidInput, "invalid JSON"
    end

    def string_field(payload, name)
      raise InvalidInput, "#{name} is required" unless payload.key?(name)

      value = payload[name]
      raise InvalidInput, "#{name} must be a string" unless value.is_a?(String)

      value
    end

    def decode_base64(data)
      Base64.strict_decode64(data)
    rescue ArgumentError
      raise InvalidInput, "data must be strict base64"
    end
  end
end
