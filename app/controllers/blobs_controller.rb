class BlobsController < ApplicationController
  # Placeholder actions so the authentication layer can be exercised.
  # Replaced by the real blobs API in the next step.
  def create
    render json: { status: "placeholder" }
  end

  def show
    render json: { status: "placeholder", id: params[:id] }
  end
end
