# 開発用フォルダの DB。普段使いのデータで置き換えられる。
class DevelopmentDatabase
  attr_reader :source_path

  def initialize(source_path)
    @source_path = Pathname(source_path)
  end

  # 複数の DB があるときは、本体（primary）だけを対象にする
  def path
    @path ||= configuration&.values_at("adapter", "database")&.then do |adapter, database|
      Pathname(database).expand_path(source_path) if adapter == "sqlite3" && database.present?
    end
  end

  # 置き換えられない理由
  def blocker
    if path.nil?
      "開発用の DB の場所が分かりません（SQLite だけに対応しています）"
    elsif !path.to_s.start_with?("#{source_path}/")
      "開発用の DB が開発用フォルダの外にあります：#{path}"
    elsif in_use?
      "開発用の DB を使用中です。開発サーバーや Rails コンソールを止めてください"
    end
  end

  private
    def configuration
      Source::DatabaseConfiguration.new(source_path).development&.first
    end

    def in_use?
      server_running? || opened?
    end

    # DB にまだ接続していないサーバーも見つける。PID が使い回されていることがあるので、フォルダも確かめる
    def server_running?
      pid = source_path.join("tmp/pids/server.pid").read.to_i
      pid.positive? && File.realpath("/proc/#{pid}/cwd") == source_path.realpath.to_s
    rescue SystemCallError
      false
    end

    def opened?
      path.exist? && Dir.glob("/proc/[0-9]*/fd/*").any? { linked_to?(it, path.realpath.to_s) }
    end

    # ほかの利用者のプロセスや、調べる間に終わったプロセスは読めない
    def linked_to?(link, target)
      File.readlink(link) == target
    rescue SystemCallError
      false
    end
end
