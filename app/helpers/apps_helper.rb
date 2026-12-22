module AppsHelper
  # 動作中のはずなのに /up が応答しないときは、そのことを示す
  def app_status(app)
    app.running? && !app.healthy? ? "unresponsive" : app.status
  end

  OPERATION_STATUS_NAMES = { "processing" => "実行中", "completed" => "完了", "failed" => "失敗" }

  def operation_status_name(operation)
    OPERATION_STATUS_NAMES.fetch(operation.status)
  end

  def home_path(path)
    path.to_s.sub(/\A#{Regexp.escape(Dir.home)}(?=\/)/, "~")
  end
end
