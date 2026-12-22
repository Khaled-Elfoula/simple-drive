module Storage
  # Single place for reading backend settings. Missing or invalid values raise
  # Storage::Error (so callers return a JSON 502) and log the variable name only,
  # never its value.
  module Config
    module_function

    def fetch(name)
      value = ENV[name]
      fail!("#{name} is not set") if value.nil? || value.strip.empty?

      value
    end

    def fetch_integer(name)
      integer(name, fetch(name))
    end

    def integer(name, value)
      return value if value.is_a?(Integer)

      number = Integer(value.to_s, 10, exception: false)
      fail!("#{name} must be a number") if number.nil?

      number
    end

    def fail!(message)
      Rails.logger.error("Storage configuration error: #{message}")
      raise Storage::Error, message
    end
  end
end
