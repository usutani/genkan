# systemd のユーザーサービス。状態と設定を読み、起動・停止する。
class Unit
  PROPERTIES = %w[ Id LoadState ActiveState SubState WorkingDirectory Environment EnvironmentFiles ActiveEnterTimestampMonotonic ]
  LOG_LINES = 200
  BOOT_PERIOD = 30.seconds
  # systemctl show は、空白や記号を含むものを "…" で囲み、改行などを \n のように書く
  ENVIRONMENT_VARIABLE = /"((?:\\.|[^"\\])*)"|(\S+)/
  ESCAPES = { "n" => "\n", "t" => "\t" }

  attr_reader :name

  class << self
    # 運用フォルダを持つ（git の worktree で動く）サービスだけを返す
    def all
      installed.select(&:live?)
    end

    # 自分で書いたものや、運用フォルダがなくなったものも含む、すべてのサービス
    def installed
      names = Command.run("systemctl", "--user", "list-unit-files", "--type=service", "--no-legend", "--plain").output
        .lines.map { it.split.first.to_s.delete_suffix(".service") }.reject { it.blank? || it.end_with?("@") }

      find_all(names)
    end

    # まとめて調べ、systemctl の実行を1回で済ませる
    def find_all(names)
      if names.any?
        ids = names.map { "#{it}.service" }
        properties = read_properties(ids).index_by { it["Id"] }

        names.map { new(it, properties.fetch("#{it}.service", {})) }
      else
        []
      end
    end

    def read_properties(ids)
      Command.run("systemctl", "--user", "show", "--property=#{PROPERTIES.join(",")}", "--", *ids).output
        .split(/\n\n+/).map { parse_properties it }
    end

    private
      # EnvironmentFiles は、ファイルの数だけ行が続く
      def parse_properties(section)
        section.lines(chomp: true).map { it.split("=", 2) }.group_by(&:first).transform_values { |pairs| pairs.map(&:last).join("\n") }
      end
  end

  def initialize(name, properties = nil)
    @name = name
    @properties = properties
  end

  def status
    case properties["ActiveState"]
    when "active", "reloading" then "running"
    when "activating" then awaiting_restart? ? "failed" : "starting"
    when "failed" then "failed"
    else "stopped"
    end
  end

  def running?
    status == "running"
  end

  # 異常終了して、systemd による自動の再起動を待っているか。起動するたびに落ちるものは、これをくり返す
  def awaiting_restart?
    properties["SubState"].in? %w[ auto-restart auto-restart-queued ]
  end

  # 動き始めたばかりで、まだ応答しなくてもおかしくないか
  def booting?
    running? && Process.clock_gettime(Process::CLOCK_MONOTONIC) - properties["ActiveEnterTimestampMonotonic"].to_i / 1_000_000.0 < BOOT_PERIOD
  end

  # 終わったか、もうないか。systemctl が答えなければ分からないので、終わったとはみなさない
  def ended?
    properties["ActiveState"].in? %w[ inactive failed ]
  end

  def exists?
    properties["LoadState"] == "loaded"
  end

  def live?
    exists? && live_path.present? && live_path.join(".git").file?
  end

  def live_path
    Pathname(properties["WorkingDirectory"].delete_prefix("!")) if properties["WorkingDirectory"].present?
  end

  # サービスに渡る環境変数。systemd と同じく、EnvironmentFile= のものを優先する
  def environment
    @environment ||= environment_files.map(&:read).reduce(inline_environment, :merge)
  end

  # 同じ環境変数で別のコマンドを動かすときに、systemd-run に渡す引数。ファイルは、中身が見えないように場所で渡す
  def environment_options
    [ *inline_environment.map { |name, value| "--setenv=#{name}=#{value}" }, *environment_files.map { "--property=EnvironmentFile=#{it}" } ]
  end

  def port
    environment["PORT"]&.to_i
  end

  def database_path
    if live_path
      Pathname(environment.fetch("DATABASE_PATH", "storage/production.sqlite3")).expand_path(live_path)
    end
  end

  # 本文は読まない。壊れていると、読むときに例外になるため。
  # 再試行もしない。Net::HTTP の既定では1回やり直し、待つ時間が2倍になるため
  def healthy?
    port.present? && Net::HTTP.start("127.0.0.1", port, open_timeout: 1, read_timeout: 3, max_retries: 0) do |http|
      http.request_get("/up") { |response| return response.is_a?(Net::HTTPSuccess) }
    end
  rescue SystemCallError, IOError, Timeout::Error, Net::HTTPBadResponse
    false
  end

  def log
    result = Command.run("journalctl", "--user", "--unit=#{name}.service", "--lines=#{LOG_LINES}", "--no-pager", "--output=short-iso")
    result.output.presence || result.error
  end

  def start
    control "start"
  end

  def stop
    control "stop"
  end

  def restart
    control "restart"
  end

  private
    def properties
      @properties ||= self.class.read_properties([ "#{name}.service" ]).first || {}
    end

    def inline_environment
      properties["Environment"].to_s.scan(ENVIRONMENT_VARIABLE).map do |quoted, plain|
        plain || quoted.gsub(/\\(.)/) { ESCAPES.fetch($1, $1) }
      end.filter_map { it.split("=", 2) if it.include?("=") }.to_h
    end

    def environment_files
      properties["EnvironmentFiles"].to_s.lines(chomp: true).map { EnvironmentFile.new(it) }
    end

    def control(action)
      Command.run! "systemctl", "--user", action, "#{name}.service"
      @properties = @environment = nil
    end
end
