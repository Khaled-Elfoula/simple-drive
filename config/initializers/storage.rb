# SPEC.md: LOCAL_STORAGE_PATH is required when STORAGE_BACKEND is local,
# including when STORAGE_BACKEND is not set (local is the default).
if ENV.fetch("STORAGE_BACKEND", "local") == "local" && ENV["LOCAL_STORAGE_PATH"].to_s.strip.empty?
  raise "LOCAL_STORAGE_PATH is not set. It is required when STORAGE_BACKEND is local."
end
