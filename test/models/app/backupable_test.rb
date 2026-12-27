require "test_helper"

class App::BackupableTest < ActiveSupport::TestCase
  setup do
    @app = apps(:shopping)
    @database = work.join("production.sqlite3")
    SQLite3::Database.new(@database.to_s) { it.execute "CREATE TABLE items (name TEXT)"; it.execute "INSERT INTO items VALUES ('牛乳')" }
    @units["shopping"]["Environment"] = "PORT=3101 DATABASE_PATH=#{@database}"
    @units["genkan"] = { "WorkingDirectory" => "/home/me/Work/genkan-live", "Environment" => "PORT=7101 DATABASE_PATH=#{@database}" }
  end

  test "手動でバックアップを取る" do
    assert @app.back_up.completed?

    backup = @app.backups.sole
    assert_equal "手動", backup.kind
    assert_equal [ [ "牛乳" ] ], SQLite3::Database.new(backup.path.to_s).execute("SELECT name FROM items")
  end

  test "手動のバックアップは10件を残し、ほかの種類には触れない" do
    directory = work.join("backups").tap(&:mkpath)
    others = %w[ 2020-01-01.sqlite3 production-20200101-000000.sqlite3 ].each { directory.join(it).write("") }
    12.times { directory.join("manual-20200101-0000#{it.to_s.rjust(2, "0")}.sqlite3").write("") }

    @app.back_up

    names = directory.children.map { it.basename.to_s }
    assert_equal 10, names.grep(/\Amanual-/).size
    assert_empty others - names
  end

  test "DB がなければ失敗" do
    @database.delete

    assert_match "見つかりません", @app.back_up.message
    assert_not @database.exist?
  end

  test "毎日のバックアップを、追加したものすべてで取る" do
    @units["shopping"]["Environment"] = "PORT=3101 DATABASE_PATH=#{work.join("shopping/production.sqlite3")}"
    work.join("shopping").mkpath
    FileUtils.cp @database, work.join("shopping")
    directory = work.join("backups").tap(&:mkpath)
    directory.join("#{30.days.ago.to_date}.sqlite3").write("")
    directory.join("#{29.days.ago.to_date}.sqlite3").write("")

    DailyBackupJob.perform_now

    assert_equal [ "#{29.days.ago.to_date}.sqlite3", "#{Date.current}.sqlite3" ], directory.children.map { it.basename.to_s }.sort
    assert_equal [ "#{Date.current}.sqlite3" ], work.join("shopping/backups").children.map { it.basename.to_s }
  end

  test "毎日のバックアップが一度も作れていなければ分かる" do
    @app.update! added_at: 1.day.ago
    assert_not @app.backup_stale?

    @app.update! added_at: 3.days.ago
    assert @app.backup_stale?
  end

  test "毎日のバックアップが途切れたら分かる" do
    @app.update! added_at: 1.day.ago
    assert_not @app.backup_stale?

    path = work.join("backups/2020-01-01.sqlite3").tap { it.dirname.mkpath }
    path.write ""
    path.utime 3.days.ago.to_time, 3.days.ago.to_time
    assert App.find(@app.id).backup_stale?
  end
end
