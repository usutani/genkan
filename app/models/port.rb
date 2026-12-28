# 標準手順で追加する自作アプリに割り当てるポート。
class Port
  RANGE = 7201..7299

  class << self
    # 停止中のサービスのポートと、追加の途中でまだサービスができていないもののポートも避ける
    def next_available
      reserved = Unit.installed.filter_map(&:port) | Operation.processing.where.not(port: nil).pluck(:port)
      published = Tailnet.ports

      RANGE.find { reserved.exclude?(it) && published.exclude?(Tailnet.port_for(it)) && free?(it) }
    end

    private
      def free?(port)
        TCPServer.new("127.0.0.1", port).close
        true
      rescue SystemCallError
        false
      end
  end
end
