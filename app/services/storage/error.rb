module Storage
  # Raised by every adapter when the backend cannot store or return bytes.
  class Error < StandardError; end
end
