require "test_helper"

class App::PullableTest < ActiveSupport::TestCase
  setup do
    @source = create_source(files: { "config/database.yml" => <<~YAML })
      development:
        adapter: sqlite3
        database: storage/development.sqlite3
      production:
        adapter: sqlite3
        database: storage/production.sqlite3
    YAML
    @live_database = work.join("production.sqlite3").tap { it.write "" }
    @development_database = @source.join("storage/development.sqlite3")
    @units["shopping"]["Environment"] = "PORT=3101 DATABASE_PATH=#{@live_database}"
    @app = apps(:shopping)
    @app.update! source_path: @source.to_s
  end

  test "今のデータをコピーする" do
    assert @app.pull.processing?

    assert launched_command.any? { it.end_with?("script/pull-live") }
    assert_equal [ @source, @live_database, @development_database, "/usr/bin/mise" ].map(&:to_s), launched_command.last(4)
  end

  test "バックアップをコピーする" do
    path = work.join("backups/2026-12-01.sqlite3").tap { it.dirname.mkpath }
    path.write ""

    @app.pull @app.backups.sole
    assert_equal path.to_s, launched_command[-3]
  end

  test "開発 DB を開いているプロセスがあればコピーしない" do
    @development_database.dirname.mkpath
    @development_database.open("w") do
      assert_match "使用中", assert_raises(Command::Failed) { @app.pull }.message
    end

    assert_nil App.find(@app.id).data_pull_blocker
  end

  test "開発サーバーが動いていればコピーしない" do
    pid = spawn("sleep", "30", chdir: @source.to_s)
    @source.join("tmp/pids").mkpath
    @source.join("tmp/pids/server.pid").write pid.to_s
    assert_match "使用中", @app.data_pull_blocker

    @source.join("tmp/pids/server.pid").write Process.pid.to_s
    assert_nil @app.data_pull_blocker, "PID が別のプロセスに使い回されている"
  ensure
    Process.kill "TERM", pid
    Process.wait pid
  end

  test "SQLite でないものや、フォルダの外の DB には触れない" do
    @source.join("config/database.yml").write "development:\n  adapter: postgresql\n  database: notes\n"
    assert_match "場所が分かりません", @app.data_pull_blocker

    @source.join("config/database.yml").write "development:\n  # adapter: sqlite3\n"
    assert_match "場所が分かりません", App.find(@app.id).data_pull_blocker

    @source.join("config/database.yml").write "development:\n  adapter: sqlite3\n  database: #{@live_database}\n"
    assert_match "外にあります", App.find(@app.id).data_pull_blocker
  end
end
