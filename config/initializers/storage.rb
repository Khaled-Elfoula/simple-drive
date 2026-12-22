# SPEC.md: STORAGE_BACKEND must be local, database, s3 or ftp (local is the default).
backends = %w[local database s3 ftp]
backend = ENV.fetch("STORAGE_BACKEND", "local")

unless backends.include?(backend)
  raise "STORAGE_BACKEND is invalid: #{backend.inspect}. Must be one of: #{backends.join(', ')}."
end

if backend == "local" && ENV["LOCAL_STORAGE_PATH"].to_s.strip.empty?
  raise "LOCAL_STORAGE_PATH is not set. It is required when STORAGE_BACKEND is local."
end

if backend == "s3"
  missing = %w[S3_ENDPOINT S3_BUCKET S3_REGION S3_ACCESS_KEY_ID S3_SECRET_ACCESS_KEY]
            .select { |name| ENV[name].to_s.strip.empty? }
  raise "#{missing.join(', ')} not set. Required when STORAGE_BACKEND is s3." if missing.any?
end

if backend == "ftp"
  missing = %w[FTP_HOST FTP_PORT FTP_USER FTP_PASSWORD]
            .select { |name| ENV[name].to_s.strip.empty? }
  raise "#{missing.join(', ')} not set. Required when STORAGE_BACKEND is ftp." if missing.any?

  unless ENV["FTP_PORT"].to_s.match?(/\A\d+\z/)
    raise "FTP_PORT must be a number."
  end
end
