# SPEC.md: if API_TOKEN is unset, the app refuses to start.
if ENV["API_TOKEN"].to_s.strip.empty?
  raise "API_TOKEN is not set. Set it in the environment (see .env.example)."
end
