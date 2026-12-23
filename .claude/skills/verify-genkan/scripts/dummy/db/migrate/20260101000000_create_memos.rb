class CreateMemos < ActiveRecord::Migration[8.1]
  def change
    create_table(:memos) { |t| t.string :body, null: false }
  end
end
