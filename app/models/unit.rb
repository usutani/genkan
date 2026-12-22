# systemd のユーザーサービス。状態と設定を読み、起動・停止する。
class Unit
  PROPERTIES = %w[ Id LoadState ActiveState WorkingDirectory Environment ActiveEnterTimestampMonotonic ]
  LOG_LINES = 200
  BOOT_PERIOD = 30.seconds

  attr_reader :name

  class << self
    # 普段使い用フォルダを持つ（git の worktree で動く）サービスだけを返す
    def all
      names = Command.run("systemctl", "--user", "list-unit-files", "--type=service", "--no-legend", "--plain").output
        .lines.map { it.split.first.to_s.delete_suffix(".service") }.reject { it.blank? || it.end_with?("@") }

      find_all(names).select(&:live?)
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
        .split(/\n\n+/).map { |section| section.lines.to_h { it.chomp.split("=", 2) } }
    end
  end

  def initialize(name, properties = nil)
    @name = name
    @properties = properties
  end

  def status
    case properties["ActiveState"]
    when "active", "reloading" then "running"
    when "activating" then "starting"
    when "failed" then "failed"
    else "stopped"
    end
  end

  def running?
    status == "running"
  end

  # 動き始めたばかりで、まだ応答しなくてもおかしくないか
  def booting?
    running? && Process.clock_gettime(Process::CLOCK_MONOTONIC) - properties["ActiveEnterTimestampMonotonic"].to_i / 1_000_000.0 < BOOT_PERIOD
  end

  # 動作中か、起動や停止の途中か
  def busy?
    properties["ActiveState"].in? %w[ active activating deactivating reloading ]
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

  def environment
    @environment ||= Shellwords.split(properties["Environment"].to_s).filter_map { it.split("=", 2) if it.include?("=") }.to_h
  end

  def port
    environment["PORT"]&.to_i
  end

  def database_path
    if live_path
      Pathname(environment.fetch("DATABASE_PATH", "storage/production.sqlite3")).expand_path(live_path)
    end
  end

  def healthy?
    port.present? && Net::HTTP.start("127.0.0.1", port, open_timeout: 1, read_timeout: 3) { it.get("/up") }.is_a?(Net::HTTPSuccess)
  rescue SystemCallError, IOError, Timeout::Error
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

  def restart(wait: true)
    control "restart", *("--no-block" unless wait)
  end

  private
    def properties
      @properties ||= self.class.read_properties([ "#{name}.service" ]).first || {}
    end

    def control(*arguments)
      Command.run! "systemctl", "--user", *arguments, "#{name}.service"
      @properties = @environment = nil
    end
end
