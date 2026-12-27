# git 以外の外部コマンド（systemctl、systemd-run、tailscale など）を実際には動かさず、記録だけする。
module CommandTestHelper
  extend ActiveSupport::Concern

  module Interception
    mattr_accessor :handler

    def run(*arguments, **options)
      if arguments.include?("git") || handler.nil?
        super
      else
        handler.call(arguments.map(&:to_s))
      end
    end

    def find(name)
      handler ? "/usr/bin/#{name}" : super
    end
  end

  included do
    setup do
      @commands = []
      @units = { "shopping" => { "ActiveState" => "active", "WorkingDirectory" => "/home/me/Work/shopping-live", "Environment" => "RAILS_ENV=production PORT=3101 DATABASE_PATH=/home/me/.local/share/shopping/production.sqlite3" } }
      Interception.handler = method(:handle_command)
      Port.stubs(:free?).returns(true)
      Operation.stubs(:directory).returns(work.join("operations"))
    end

    teardown { Interception.handler = nil }
  end

  private
    def handle_command(arguments)
      @commands << arguments

      if @failing_command && arguments.join(" ").include?(@failing_command)
        Command::Result.new(output: "", error: "失敗の理由", success: false)
      else
        Command::Result.new(output: command_output(arguments), error: "", success: true)
      end
    end

    def command_output(arguments)
      case arguments
      in [ "systemctl", "--user", "list-unit-files", * ]
        @units.keys.map { "#{it}.service enabled enabled" }.join("\n")
      in [ "systemctl", "--user", "show", /property/, "--", *ids ]
        ids.map { unit_output(it) }.join("\n\n")
      in [ "tailscale", "status", * ]
        { BackendState: "Running", Self: { DNSName: "pc.example.ts.net." } }.to_json
      in [ "tailscale", "serve", "status", * ]
        { TCP: { "47201" => { HTTPS: true } } }.to_json
      in [ "journalctl", * ]
        "ログの1行目"
      else
        ""
      end
    end

    def unit_output(id)
      properties = @units[id.delete_suffix(".service")]
      defaults = { "Id" => id, "LoadState" => properties ? "loaded" : "not-found", "ActiveState" => "inactive" }
      defaults.merge(properties.to_h).flat_map { |name, values| Array(values).map { "#{name}=#{it}" } }.join("\n")
    end

    def assert_command(*expected)
      assert @commands.any? { it.first(expected.size) == expected }, "#{expected.inspect} が実行されていません：#{@commands.inspect}"
    end

    def assert_no_command(*expected)
      assert @commands.none? { it.first(expected.size) == expected }, "#{expected.inspect} が実行されました"
    end

    # systemd-run で切り離して実行した操作のコマンド
    def launched_command
      launch = @commands.reverse.find { it.first == "systemd-run" }
      launch&.drop(launch.index("--") + 1)
    end

    # そのときに systemd-run に渡した設定
    def launch_options
      launch = @commands.reverse.find { it.first == "systemd-run" }
      launch.take(launch.index("--"))
    end
end

Command.singleton_class.prepend CommandTestHelper::Interception
