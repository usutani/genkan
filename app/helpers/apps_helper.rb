module AppsHelper
  # 動作中のはずなのに /up が応答しないときは、起動の途中か、応答なしかを示す
  def app_status(app)
    if !app.running? || app.healthy?
      app.status
    elsif app.booting?
      "starting"
    else
      "unresponsive"
    end
  end

  # tailnet で開けるか、開けるなら公開しているのは誰か
  def publication_status(app)
    if app.running? && !app.published?
      "公開されていません"
    elsif app.published_by_genkan?
      "genkan が公開"
    elsif app.running?
      "アプリ自身が公開"
    else
      "停止中"
    end
  end

  OPERATION_STATUS_NAMES = { "processing" => "実行中", "completed" => "完了", "failed" => "失敗" }

  def operation_status_name(operation)
    OPERATION_STATUS_NAMES.fetch(operation.status)
  end

  def home_path(path)
    path.to_s.sub(/\A#{Regexp.escape(Dir.home)}(?=\/)/, "~")
  end
end
