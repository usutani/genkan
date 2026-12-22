module ApplicationHelper
  STATUS_NAMES = { "running" => "動作中", "starting" => "起動中", "stopped" => "停止中", "failed" => "異常終了", "unresponsive" => "応答なし" }

  def status_tag(status)
    tag.span STATUS_NAMES.fetch(status), class: "status status--#{status}"
  end

  def local_time(time)
    time&.strftime("%Y-%m-%d %H:%M") || "なし"
  end

  # tailnet で開いているときは同じホスト名を使う。開発中に localhost で開いているときは調べる
  def launch_url_for(app)
    host = request.host.end_with?(".ts.net") ? request.host : Tailnet.dns_name

    if host
      "https://#{host}:#{Tailnet.port_for(app.port)}/"
    else
      "http://localhost:#{app.port}/"
    end
  end

  def app_icon(app)
    if app.icon_path
      image_tag app_icon_path(app), alt: "", class: "app-icon"
    else
      tag.span app.initial, class: "app-icon app-icon--initial", aria: { hidden: true }
    end
  end
end
