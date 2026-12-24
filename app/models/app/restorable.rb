# 運用環境の DB を、バックアップの内容に戻す。
module App::Restorable
  extend ActiveSupport::Concern

  def restore(backup)
    if blocker = restore_blocker(backup)
      raise Command::Failed, blocker
    end

    operations.launch "restore", "script/restore-live", backup.path, live_path, service, port, database_path, backup_directory,
      Command.find!("mise"), environment_of: unit
  end

  # genkan 自身を戻すと、操作の履歴も戻り、行っている復元の記録まで消える
  def restorable?
    !own?
  end

  # 戻せない理由
  def restore_blocker(backup)
    if !restorable?
      "genkan 自身は画面から戻せません。README の手順で、PC で戻してください"
    elsif !unit.live? || port.nil?
      "運用環境のサービスかフォルダが見つかりません：#{service}"
    elsif !database_path.file?
      "データベースが見つかりません：#{database_path}"
    elsif backup.unmerged?
      "このバックアップには、取り込まれていない変更（#{backup.name}-wal）があります"
    elsif backup.schema_versions.empty?
      "このファイルは、Rails の DB として読めません"
    elsif (versions = unknown_versions(backup)).any?
      "運用中のコードと合いません。コードにないマイグレーションがあります：#{versions.join("、")}"
    end
  end

  # 戻すときに適用するマイグレーション
  def migrations_to_apply(backup)
    migration_versions - backup.schema_versions
  end

  private
    # 片方の DB だけに適用済みのものは、運用中のコードになければそろえられない
    def unknown_versions(backup)
      current = SchemaVersions.in_use(database_path)
      ((backup.schema_versions | current) - (backup.schema_versions & current) - migration_versions).sort
    end

    def migration_versions
      live_path.glob("db/migrate/**/[0-9]*_*.rb").map { it.basename.to_s.to_i }.sort
    end
end
