Rails.application.routes.draw do
  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  get "up" => "rails/health#show", as: :rails_health_check

  post "/v1/blobs", to: "blobs#create"
  get "/v1/blobs/*id", to: "blobs#show", format: false

  # Anything else under /v1 (wrong method, missing id, unknown path) is a JSON 404.
  match "/v1/*path", to: "application#not_found", via: :all
  match "/v1", to: "application#not_found", via: :all
end
