# 専用手順の自作アプリを、genkan が tailnet に公開する設定。
#
# サービスに drop-in（追加の設定ファイル）を置き、起動時に公開、停止時に解除させる。
# bin/setup-live がサービスを作り直しても残り、genkan が止まっていても働く。
class Publication
  SERVE_TIMEOUT = 30

  def initialize(unit)
    @unit = unit
  end

  def exists?
    path.file?
  end

  # 動作中なら、再起動せずにその場で公開する
  def create
    path.dirname.mkpath
    path.write drop_in
    reload
    serve if @unit.running?
  rescue Command::Failed
    remove
    raise
  end

  # 自作アプリが自分でも公開していれば、再起動でその公開に戻る
  def destroy
    remove
    if @unit.running?
      Command.run tailscale, "serve", "--https=#{Tailnet.port_for(@unit.port)}", "off"
      @unit.restart
    end
  end

  private
    def path
      Pathname(Dir.home).join(".config/systemd/user/#{@unit.name}.service.d/genkan.conf")
    end

    # ポートはサービスの環境変数から読ませ、自作アプリの側で変えてもずれないようにする
    def drop_in
      <<~UNIT
        # genkan が作成。画面の「genkan での公開をやめる」で消える
        [Service]
        ExecStartPost=#{tailscale} serve --bg --yes --https=4${PORT} localhost:${PORT}
        ExecStopPost=-#{tailscale} serve --https=4${PORT} off
      UNIT
    end

    def remove
      path.delete if path.exist?
      path.dirname.rmdir if path.dirname.exist? && path.dirname.empty?
      reload
    end

    def reload
      Command.run! "systemctl", "--user", "daemon-reload"
    end

    # Serve が無効だと、有効にするまで待ち続けるので、時間を区切る
    def serve
      result = Command.run("timeout", SERVE_TIMEOUT.to_s, tailscale, "serve", "--bg", "--yes",
        "--https=#{Tailnet.port_for(@unit.port)}", "localhost:#{@unit.port}")
      raise Command::Failed, [ "tailscale serve を実行できませんでした。", result.error, result.output ].compact_blank.join("\n") unless result.success?
    end

    def tailscale
      Command.find("tailscale") || raise(Command::Failed, "tailscale が見つかりません")
    end
end
