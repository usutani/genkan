# この PC の tailnet でのホスト名と、公開中のポート。
class Tailnet
  class << self
    def dns_name
      Rails.cache.fetch("tailnet/dns_name", expires_in: 1.hour, skip_nil: true) do
        json("status", "--self", "--json").dig("Self", "DNSName").to_s.delete_suffix(".").presence
      end
    end

    # 切断しても、ホスト名と公開の設定は残る
    def connected?
      json("status", "--self", "--json")["BackendState"] == "Running"
    end

    def ports
      json("serve", "status", "--json").fetch("TCP", nil).to_h.keys.map(&:to_i)
    end

    # tailnet 側のポートは、ローカルのポートの頭に 4 を付けたもの
    def port_for(port)
      "4#{port}".to_i
    end

    private
      def json(*arguments)
        JSON.parse(Command.run("tailscale", *arguments).output.presence || "{}")
      rescue JSON::ParserError
        {}
      end
  end
end
