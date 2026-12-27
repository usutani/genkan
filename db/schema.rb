# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_27_140000) do
  create_table "apps", force: :cascade do |t|
    t.string "name", null: false
    t.string "service", null: false
    t.string "source_path", null: false
    t.string "procedure", null: false
    t.integer "position", null: false
    t.boolean "hidden", default: false, null: false
    t.datetime "added_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "seed_on_upgrade", default: false, null: false
    t.index ["service"], name: "index_apps_on_service", unique: true
    t.index ["source_path"], name: "index_apps_on_source_path", unique: true
  end

  create_table "operations", force: :cascade do |t|
    t.integer "app_id", null: false
    t.string "kind", null: false
    t.string "status", default: "processing", null: false
    t.text "message"
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "port"
    t.index ["app_id"], name: "index_operations_on_app_id"
    t.index ["app_id"], name: "index_operations_on_processing_app_id", unique: true, where: "status = 'processing'"
    t.index ["port"], name: "index_operations_on_processing_port", unique: true, where: "status = 'processing'"
  end

  add_foreign_key "operations", "apps"
end
