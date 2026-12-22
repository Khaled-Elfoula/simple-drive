class CreateBlobs < ActiveRecord::Migration[8.1]
  def change
    create_table :blobs do |t|
      t.string :blob_id, null: false
      t.string :storage_key, null: false
      t.string :backend, null: false
      t.integer :size, null: false
      t.datetime :created_at, null: false
    end

    add_index :blobs, :blob_id, unique: true
  end
end
