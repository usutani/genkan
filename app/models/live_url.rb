# genkan の運用環境の、tailnet での URL。開けないときは、その理由を返す。
class LiveUrl
  def initialize(unit = Unit.new(App::OWN_SERVICE))
    @unit = unit
  end

  def to_s
    "https://#{Tailnet.dns_name}:#{tailnet_port}/"
  end

  def problem
    if !@unit.live?
      "運用環境がありません。bin/setup-live で用意してください"
    elsif @unit.port.nil?
      "サービスに PORT の設定がありません"
    elsif !@unit.running?
      "動いていません。systemctl --user start #{@unit.name} で起動してください"
    elsif !@unit.healthy?
      "応答がありません。journalctl --user -u #{@unit.name} -n 50 で確かめてください"
    elsif !Tailnet.connected? || Tailnet.dns_name.nil?
      "Tailscale に接続していません。tailscale status で確かめてください"
    elsif Tailnet.ports.exclude?(tailnet_port)
      "tailnet に公開されていません。systemctl --user restart #{@unit.name} で公開し直してください"
    end
  end

  private
    def tailnet_port
      Tailnet.port_for(@unit.port)
    end
end
