class AddSeedOnUpgradeToApps < ActiveRecord::Migration[8.1]
  def change
    add_column :apps, :seed_on_upgrade, :boolean, default: false, null: false
  end
end
