class CreateOperations < ActiveRecord::Migration[8.1]
  def change
    create_table :operations do |t|
      t.references :app, null: false, foreign_key: true
      t.string :kind, null: false
      t.string :status, null: false, default: "processing"
      t.text :message
      t.datetime :started_at
      t.datetime :finished_at

      t.timestamps

      # 1つの自作アプリに対して、同時に実行できる操作は1つだけ
      t.index :app_id, unique: true, where: "status = 'processing'", name: "index_operations_on_processing_app_id"
    end
  end
end
