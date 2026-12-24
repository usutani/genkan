require "test_helper"

class App::RestorableTest < ActiveSupport::TestCase
  setup do
    @source = create_live_source(files: { "db/migrate/20260101000000_create_items.rb" => "", "db/migrate/20260102000000_add_done.rb" => "" })
    @live = work.join("notes-live")
    @database = create_database("production.sqlite3", 20260101000000, 20260102000000)
    work.join("backups").mkpath
    @units["shopping"].merge!("WorkingDirectory" => @live.to_s, "Environment" => "PORT=3101 DATABASE_PATH=#{@database}")
    @app = apps(:shopping)
  end

  test "バックアップの内容に戻す" do
    path = create_database("backups/2026-12-01.sqlite3", 20260101000000, 20260102000000)

    assert @app.restore(@app.backups.sole).processing?
    assert_equal [ path, @live, "shopping", 3101, @database, work.join("backups"), "/usr/bin/mise" ].map(&:to_s), launched_command.last(7)
    assert_includes launch_options, "--setenv=DATABASE_PATH=#{@database}"
  end

  test "古いバックアップには、足りないマイグレーションを適用する" do
    create_database("backups/2026-12-01.sqlite3", 20260101000000)

    assert_nil @app.restore_blocker(@app.backups.sole)
    assert_equal [ 20260102000000 ], @app.migrations_to_apply(@app.backups.sole)
  end

  test "コードにないマイグレーションがどちらかだけにあれば戻さない" do
    create_database("backups/2026-12-01.sqlite3", 20260101000000, 20260102000000, 20270101000000)
    assert_match "20270101000000", assert_raises(Command::Failed) { @app.restore(@app.backups.sole) }.message
    assert_nil launched_command

    SQLite3::Database.new(@database.to_s) { it.execute "INSERT INTO schema_migrations VALUES ('20270101000000')" }
    assert_nil @app.restore_blocker(@app.backups.sole), "両方にあれば、コードから消したマイグレーション"

    SQLite3::Database.new(@database.to_s) { it.execute "INSERT INTO schema_migrations VALUES ('20250101000000')" }
    assert_match "20250101000000", @app.restore_blocker(@app.backups.sole)
  end

  test "運用中の DB の、-wal にある変更も読む" do
    create_database("backups/2026-12-01.sqlite3", 20260101000000, 20270101000000)
    connection = SQLite3::Database.new(@database.to_s)
    connection.execute "PRAGMA journal_mode = WAL"
    connection.execute "INSERT INTO schema_migrations VALUES ('20270101000000')"

    assert_nil @app.restore_blocker(@app.backups.sole)
  ensure
    connection&.close
  end

  test "調べても、バックアップのフォルダに何も増やさない" do
    path = create_database("backups/before-restore-20261201-000000.sqlite3", 20260101000000)
    SQLite3::Database.new(path.to_s) { it.execute "PRAGMA journal_mode = WAL" }
    before = path.binread

    assert_equal "復元前", @app.backups.sole.kind
    assert_equal [ 20260101000000 ], @app.backups.sole.schema_versions
    assert_equal [ path ], path.dirname.children
    assert_equal before, path.binread
  end

  test "Rails の DB でないものや、変更が -wal に残っているものには戻さない" do
    path = work.join("backups/copied.sqlite3").tap { it.write "メモ" }
    assert_match "読めません", @app.restore_blocker(@app.backups.sole)

    work.join("backups/copied.sqlite3-wal").write "x"
    assert_match "取り込まれていない", @app.restore_blocker(Backup.new(path))
  end

  test "genkan 自身は戻さない" do
    assert_not apps(:genkan).restorable?
    assert_match "genkan 自身", apps(:genkan).restore_blocker(Backup.new(@database))
  end

  private
    def create_database(name, *versions)
      work.join(name).tap do |path|
        path.dirname.mkpath
        SQLite3::Database.new(path.to_s) do |database|
          database.execute "CREATE TABLE schema_migrations (version TEXT)"
          versions.each { database.execute "INSERT INTO schema_migrations VALUES (?)", [ it.to_s ] }
        end
      end
    end
end
