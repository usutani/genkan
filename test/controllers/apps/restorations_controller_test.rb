require "test_helper"

class Apps::RestorationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    work.join("backups").mkpath
    @backup = work.join("backups/2026-12-01.sqlite3").tap { it.write "" }
    @units["shopping"]["Environment"] = "PORT=3101 DATABASE_PATH=#{work.join("production.sqlite3")}"
    @app = apps(:shopping)
  end

  test "一覧から選び、確かめてから戻す" do
    App.any_instance.stubs(restore_blocker: nil, migrations_to_apply: [ 1 ])

    get app_backups_path(@app)
    assert_select "a[href=?]", new_app_restoration_path(@app, backup: "2026-12-01.sqlite3")

    get new_app_restoration_path(@app, backup: "2026-12-01.sqlite3")
    assert_select ".facts__value", text: /1件を適用/

    post app_restoration_path(@app), params: { backup: "2026-12-01.sqlite3" }
    assert_redirected_to app_operation_path(@app, @app.operations.last)
    assert_includes launched_command, @backup.to_s
  end

  test "戻せない理由を示す" do
    get new_app_restoration_path(@app, backup: "2026-12-01.sqlite3")
    assert_select ".flash--alert", text: /戻せません/
    assert_select "button[disabled]", 1

    post app_restoration_path(@app), params: { backup: "2026-12-01.sqlite3" }
    assert_nil launched_command
  end

  test "一覧にないファイルは受け付けない" do
    post app_restoration_path(@app), params: { backup: "../production.sqlite3" }

    assert_response :not_found
    assert_nil launched_command
  end

  test "genkan 自身には出さない" do
    @units["genkan"] = { "WorkingDirectory" => "/home/me/Work/genkan-live", "Environment" => "PORT=7101 DATABASE_PATH=#{work.join("production.sqlite3")}" }

    get app_backups_path(apps(:genkan))
    assert_select ".backup", 1
    assert_select ".backup__action", 0
  end
end
