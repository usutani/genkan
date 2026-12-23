# 運用データを、開発 DB に持ってくる。
module App::Pullable
  extend ActiveSupport::Concern

  # バックアップを渡さなければ、今のデータを使う。どちらも読むだけで、運用環境の側は変えない
  def pull(backup = nil)
    raise Command::Failed, data_pull_blocker if data_pull_blocker

    from = backup&.path || database_path
    raise Command::Failed, "データベースが見つかりません：#{from}" unless from&.file?

    operations.launch "pull", "script/pull-live", source_path, from, development_database.path, Command.find!("mise")
  end

  def data_pull_blocker
    development_database.blocker
  end

  def development_database
    @development_database ||= DevelopmentDatabase.new(source_path)
  end
end
