module App::Backupable
  extend ActiveSupport::Concern

  included do
    delegate :database_path, to: :unit
  end

  class_methods do
    def back_up_daily
      added.each do |app|
        Backup.create_daily app.database_path, app.backup_directory
      rescue Command::Failed, SystemCallError, SQLite3::Exception => error
        Rails.logger.error "#{app.service} のバックアップに失敗しました：#{error.message}"
      end
    end
  end

  def back_up
    operations.perform("backup") { Backup.create_manual(database_path, backup_directory) }
  end

  def backups
    @backups ||= Backup.all_in(backup_directory)
  end

  # 標準手順では DB を運用フォルダに置くので、バックアップは別の場所にする
  def backup_directory
    if standard?
      Pathname(Dir.home).join(".local/share", service, "backups")
    else
      (database_path&.dirname || live_path).join("backups")
    end
  end

  # 毎日のバックアップが途切れているか、追加してから一度も作れていないとき
  def backup_stale?
    if daily = backups.find { it.kind == "毎日" }
      daily.stale?
    else
      added? && added_at.before?(Backup::STALE_AFTER.ago)
    end
  end
end
