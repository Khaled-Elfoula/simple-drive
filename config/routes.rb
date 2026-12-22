Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  get "up" => "rails/health#show", as: :rails_health_check

  # Placeholder endpoints until the blobs API is implemented.
  post "/v1/blobs", to: "blobs#create"
  get "/v1/blobs/*id", to: "blobs#show", format: false
end
