class AddPortToOperations < ActiveRecord::Migration[8.1]
  def change
    add_column :operations, :port, :integer
    add_index :operations, :port, unique: true, where: "status = 'processing'", name: "index_operations_on_processing_port"
  end
end
