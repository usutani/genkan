class CreateApps < ActiveRecord::Migration[8.1]
  def change
    create_table :apps do |t|
      t.string :name, null: false
      t.string :service, null: false, index: { unique: true }
      t.string :source_path, null: false, index: { unique: true }
      t.string :procedure, null: false
      t.integer :position, null: false
      t.boolean :hidden, null: false, default: false
      t.datetime :added_at

      t.timestamps
    end
  end
end
