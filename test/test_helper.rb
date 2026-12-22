ENV["RAILS_ENV"] ||= "test"

# The app refuses to boot without API_TOKEN and, for the default local backend,
# LOCAL_STORAGE_PATH. Tests provide their own values so they never depend on
# (or touch) the developer's .env or development storage.
ENV["API_TOKEN"] ||= "test-token"
ENV["STORAGE_BACKEND"] ||= "local"
ENV["LOCAL_STORAGE_PATH"] ||= File.expand_path("../tmp/test_storage", __dir__)

require_relative "../config/environment"
require "rails/test_help"

module ActiveSupport
  class TestCase
    # Tests run in a single process: thread-parallel workers share one pinned
    # SQLite connection and fail with "cannot start a transaction within a
    # transaction", and process workers are not available on Windows.
    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Add more helper methods to be used by all tests here...
  end
end
