# 自作アプリの代わりに、決まった応答を返すだけのサーバー
module HealthCheckTestHelper
  # 本文が gzip でないものと、長さが数字でないもの
  BROKEN_HEADERS = [ "Content-Encoding: gzip\r\nContent-Length: 5", "Content-Length: abc" ]

  private
    # root は、/up 以外に返す応答
    def with_health_check(response = http_response("200 OK"), root: response)
      server = TCPServer.new("127.0.0.1", 0)
      thread = Thread.new do
        loop do
          client = server.accept
          client.write client.readpartial(4096).start_with?("GET /up ") ? response : root
          client.close
        end
      end
      yield server.addr[1]
    ensure
      thread&.kill
      server&.close
    end

    def http_response(status, headers = "Content-Length: 5")
      "HTTP/1.1 #{status}\r\n#{headers}\r\nConnection: close\r\n\r\nhello"
    end
end
