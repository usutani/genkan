require "test_helper"

class Apps::OperatingTest < ActionDispatch::IntegrationTest
  setup { @app = apps(:shopping) }

  test "起動・停止・再起動" do
    post app_run_path(@app)
    assert_command "systemctl", "--user", "start", "shopping.service"
    delete app_run_path(@app)
    assert_command "systemctl", "--user", "stop", "shopping.service"
    post app_restart_path(@app)
    assert_redirected_to app_path(@app)
    assert_equal "再起動しました", flash[:notice]
  end

  test "失敗した理由を示す" do
    @failing_command = "restart"
    post app_restart_path(@app)

    assert_match "失敗の理由", flash[:alert]
  end

  test "genkan 自身の再起動は、進み具合を表示する" do
    app = apps(:genkan)
    post app_restart_path(app)

    assert_redirected_to app_operation_path(app, app.operations.last)
    follow_redirect!
    assert_select "[data-controller=refresh]", 1
  end

  test "genkan 自身の停止は断る" do
    delete app_run_path(apps(:genkan))

    assert_no_command "systemctl", "--user", "stop"
    assert flash[:alert]
  end

  test "ログ" do
    get app_log_path(@app)
    assert_select "pre.log", text: "ログの1行目"
  end

  test "並び順" do
    patch app_position_path(@app), params: { position: 1 }
    assert_equal apps(:genkan, :shopping), App.ordered.to_a
  end

  test "バックアップの一覧と、失敗の表示" do
    get app_backups_path(@app)
    assert_response :success

    post app_backups_path(@app)
    assert_redirected_to app_backups_path(@app)
    assert_match "見つかりません", flash[:alert]
  end

  test "アイコン" do
    get app_icon_path(@app)
    assert_response :not_found

    work.join("public").mkpath
    FileUtils.cp Rails.root.join("public/icon.png"), work.join("public")
    @units["shopping"]["WorkingDirectory"] = work.to_s
    get app_icon_path(@app)
    assert_equal "image/png", response.media_type
  end

  test "操作の履歴" do
    get app_operations_path(@app)
    assert_select ".operation--completed", 1

    get app_operation_path(@app, operations(:shopping_add))
    assert_response :success
    assert_select "[data-controller]", 0
  end
end
