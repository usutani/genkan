# 検証する genkan の初期データ。verify up がサンドボックスの中で実行する。
App.create!(name: "ダミーのメモ", service: "dummy-memo", source_path: "/home/verify/Work/dummy-memo", procedure: "custom", added_at: Time.current)
App.create!(name: "玄関", service: App::OWN_SERVICE, source_path: Rails.root.to_s, procedure: "custom", added_at: Time.current)
