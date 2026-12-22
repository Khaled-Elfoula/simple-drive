class BlobsController < ApplicationController
  def create
    blob = Blobs::Create.call(request.raw_post)
    render json: blob_json(blob), status: :created
  rescue Blobs::Create::InvalidInput => e
    render json: { error: e.message }, status: :bad_request
  rescue Blobs::Create::Duplicate
    render json: { error: "a blob with this id already exists" }, status: :conflict
  rescue Storage::Error
    render json: { error: "storage backend failed" }, status: :bad_gateway
  end

  def show
    result = Blobs::Fetch.call(params[:id])
    render json: {
      id: result.blob.blob_id,
      data: result.data,
      size: result.blob.size.to_s,
      created_at: result.blob.created_at.utc.iso8601
    }
  rescue Blobs::Fetch::NotFound
    render json: { error: "blob not found" }, status: :not_found
  rescue Storage::Error
    render json: { error: "storage backend failed" }, status: :bad_gateway
  end

  private

  def blob_json(blob)
    { id: blob.blob_id, size: blob.size.to_s, created_at: blob.created_at.utc.iso8601 }
  end
end
