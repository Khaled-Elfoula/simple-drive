class ApplicationController < ActionController::API
  before_action :authenticate!

  private

  def authenticate!
    return if valid_token?(bearer_token)

    render json: { error: "Unauthorized" }, status: :unauthorized
  end

  # Compares SHA-256 digests so the comparison is constant-time regardless of
  # the two strings' lengths (secure_compare alone short-circuits on length).
  def valid_token?(token)
    return false if token.blank?

    expected = ENV.fetch("API_TOKEN")
    ActiveSupport::SecurityUtils.secure_compare(
      Digest::SHA256.hexdigest(token),
      Digest::SHA256.hexdigest(expected)
    )
  end

  def bearer_token
    scheme, token = request.headers["Authorization"].to_s.split(" ", 2)
    token if scheme&.casecmp?("bearer")
  end
end
