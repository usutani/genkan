# バックアップのファイル1つ。
class Backup
  MANUAL_TO_KEEP = 10
  DAYS_TO_KEEP = 30
  STALE_AFTER = 2.days

  attr_reader :path

  class << self
    def all_in(directory)
      Pathname(directory).glob("*.sqlite3").map { new(it) }.sort_by(&:created_at).reverse
    end

    def create_manual(database_path, directory)
      create(database_path, directory.join("manual-#{Time.current.strftime("%Y%m%d-%H%M%S")}.sqlite3")).tap do
        prune directory.glob("manual-*.sqlite3").sort.reverse.drop(MANUAL_TO_KEEP)
      end
    end

    def create_daily(database_path, directory)
      create(database_path, directory.join("#{Date.current.iso8601}.sqlite3")).tap do
        oldest = (Date.current - DAYS_TO_KEEP).iso8601
        prune directory.children.select { it.basename.to_s.match?(/\A\d{4}-\d{2}-\d{2}\.sqlite3\z/) && it.basename(".sqlite3").to_s <= oldest }
      end
    end

    private
      # 動作中の SQLite を安全にコピーするため VACUUM INTO を使い、書き終えてから名前を付ける
      def create(database_path, path)
        raise Command::Failed, "データベースが見つかりません：#{database_path}" unless database_path&.file?

        path.dirname.mkpath
        temporary = path.sub_ext(".sqlite3.tmp")
        temporary.delete if temporary.exist?

        database = SQLite3::Database.new(database_path.to_s)
        begin
          database.busy_timeout = 5000
          # UTF-8 でない文字列はバイナリとして渡され、ファイル名とみなされない
          database.execute "VACUUM INTO ?", [ temporary.to_s.dup.force_encoding(Encoding::UTF_8) ]
        ensure
          database.close
        end

        temporary.rename path
        new(path)
      end

      def prune(paths)
        paths.each(&:delete)
      end
  end

  def initialize(path)
    @path = path
  end

  def name
    path.basename.to_s
  end

  def size
    path.size
  end

  def created_at
    path.mtime.in_time_zone
  end

  def stale?
    created_at.before?(STALE_AFTER.ago)
  end

  def schema_versions
    @schema_versions ||= SchemaVersions.in_file(path)
  end

  # 動作中の DB をファイルのままコピーしたものは、変更の一部が -wal に残っていることがある
  def unmerged?
    File.size?("#{path}-wal").present?
  end

  def kind
    case name
    when /\Amanual-/ then "手動"
    when /\Aproduction-/ then "更新前"
    when /\Abefore-restore-/ then "復元前"
    when /\A\d{4}-/ then "毎日"
    else "その他"
    end
  end
end
