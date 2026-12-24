# DB に適用済みのマイグレーションの番号を読む。読めなければ空。
module SchemaVersions
  class << self
    # 運用中の DB。まだ DB に入っていない -wal の変更も読む
    def in_use(path)
      read path.to_s, SQLite3::Constants::Open::READWRITE
    end

    # 変わらないファイル。横に -wal や -shm を作らない
    def in_file(path)
      read "file:#{URI::DEFAULT_PARSER.escape(path.to_s, /[%?#]/)}?immutable=1",
        SQLite3::Constants::Open::READONLY | SQLite3::Constants::Open::URI
    end

    private
      def read(name, flags)
        database = SQLite3::Database.new(name, flags: flags)
        database.busy_timeout = 5000
        database.execute("SELECT version FROM schema_migrations").flatten.map(&:to_i)
      rescue SQLite3::Exception
        []
      ensure
        database&.close
      end
  end
end
