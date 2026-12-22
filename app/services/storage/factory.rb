module Storage
  # The only place that knows concrete adapter classes.
  module Factory
    module_function

    def build(name)
      case name.to_s
      when "local"
        LocalAdapter.new
      when "database"
        DatabaseAdapter.new
      when "s3"
        S3Adapter.new
      when "ftp"
        FtpAdapter.new
      else
        raise Storage::Error, "unknown storage backend: #{name}"
      end
    end
  end
end
