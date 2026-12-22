require "test_helper"

class Apps::PullsControllerTest < ActionDispatch::IntegrationTest
  setup do
    source = create_source(files: { "config/database.yml" => "development:\n  adapter: sqlite3\n  database: storage/development.sqlite3\n" })
    database = work.join("production.sqlite3").tap { it.write "" }
    work.join("backups").mkpath
    @backup = work.join("backups/2026-12-01.sqlite3").tap { it.write "" }
    @units["shopping"]["Environment"] = "PORT=3101 DATABASE_PATH=#{database}"
    @app = apps(:shopping)
    @app.update! source_path: source.to_s
  end

  test "データを選んでコピーを始める" do
    get new_app_pull_path(@app)
    assert_select "input[type=radio]", 2

    post app_pull_path(@app), params: { backup: "2026-12-01.sqlite3" }
    assert_redirected_to app_operation_path(@app, @app.operations.last)
    assert_equal @backup.to_s, launched_command[-3]
  end

  test "一覧にないファイルは受け付けない" do
    post app_pull_path(@app), params: { backup: "../production.sqlite3" }

    assert_response :not_found
    assert_nil launched_command
  end

  test "コピーできない理由を示す" do
    DevelopmentDatabase.any_instance.stubs(:in_use?).returns(true)
    get new_app_pull_path(@app)

    assert_select ".flash--alert", text: /使用中/
    assert_select "input[type=submit][disabled]", 1
  end
end
