require "test_helper"

class AppsControllerTest < ActionDispatch::IntegrationTest
  test "管理の一覧" do
    @units["shopping"]["ActiveEnterTimestampMonotonic"] = (Process.clock_gettime(Process::CLOCK_MONOTONIC, :microsecond) - 60_000_000).to_s
    Unit.any_instance.stubs(:healthy?).returns(false)
    get apps_path

    assert_response :success
    assert_select ".app-card", 2
    assert_select ".app-card--alert .status--unresponsive", 1
  end

  test "応答が壊れているアプリがあっても、一覧と詳細を表示する" do
    @units["shopping"]["ActiveEnterTimestampMonotonic"] = (Process.clock_gettime(Process::CLOCK_MONOTONIC, :microsecond) - 60_000_000).to_s
    HealthCheckTestHelper::BROKEN_HEADERS.each do |headers|
      with_health_check(http_response("500 Internal Server Error", headers)) do |port|
        @units["shopping"]["Environment"] = "PORT=#{port}"

        [ apps_path, app_path(apps(:shopping)) ].each do |path|
          get path
          assert_response :success
          assert_select ".status--unresponsive", 1
        end
      end
    end
  end

  test "動き始めたばかりなら、応答しなくても起動中" do
    @units["shopping"]["ActiveEnterTimestampMonotonic"] = (Process.clock_gettime(Process::CLOCK_MONOTONIC, :microsecond) - 5_000_000).to_s
    Unit.any_instance.stubs(:healthy?).returns(false)
    get app_path(apps(:shopping))

    assert_select ".status--starting", 1
    assert_select "[data-controller=refresh]", 1
  end

  test "起動に時間がかかっても、応答を取り戻すまで読み直す" do
    @units["shopping"]["ActiveEnterTimestampMonotonic"] = (Process.clock_gettime(Process::CLOCK_MONOTONIC, :microsecond) - 60_000_000).to_s
    Unit.any_instance.stubs(:healthy?).returns(false)
    get app_path(apps(:shopping))

    assert_select ".status--unresponsive", 1
    assert_select "[data-controller=refresh]", 1
  end

  test "リンクに触れただけでは、先に読み込まない" do
    get apps_path

    assert_select "meta[name=turbo-prefetch][content=false]", 1
  end

  test "詳細" do
    get app_path(apps(:shopping))

    assert_response :success
    assert_select "form[action='#{app_run_path(apps(:shopping))}'] button", text: "停止"
  end

  test "異常終了と再起動をくり返すものを目立たせ、止められるようにする" do
    @units["shopping"].merge! "ActiveState" => "activating", "SubState" => "auto-restart"
    get apps_path
    assert_select ".app-card--alert .status--failed", 1

    get app_path(apps(:shopping))
    assert_select "[data-controller=refresh] .status--failed", 1
    assert_select "button", text: "停止"
    assert_select "button", text: "起動", count: 0
  end

  test "失敗して止まったものには起動を出す" do
    @units["shopping"].merge! "ActiveState" => "failed", "SubState" => "failed"
    get app_path(apps(:shopping))

    assert_select "button", text: "起動"
    assert_select "button", text: "停止", count: 0
  end

  test "genkan 自身には停止を出さない" do
    @units["genkan"] = { "ActiveState" => "active", "Environment" => "PORT=7101" }
    get app_path(apps(:genkan))

    assert_select "button", text: "再起動"
    assert_select "button", text: "停止", count: 0
  end

  test "候補の一覧と確認画面" do
    path = create_source
    create_source "old", files: { "package.json" => "{}" }

    with_source_directories(work) do
      get new_app_path
      assert_select ".source", 2
      assert_select ".source--unavailable .source__reason", text: /Node\.js/

      get new_app_path(source: path)
      assert_select "input[name='app[name]'][value='notes']"
      assert_select ".facts__value", text: "7202"
    end
  end

  test "production の設定が空のものがあっても、ほかのものは追加できる" do
    path = create_source
    create_source "old", files: { "config/database.yml" => "production:\n  # adapter: sqlite3\n" }

    with_source_directories(work) do
      get new_app_path
      assert_response :success
      assert_select ".source", 2
      assert_select ".source--unavailable", 1
      assert_select ".source--unavailable .source__reason", text: "追加できません：config/database.yml の production の設定を読めません"

      post apps_path, params: { app: { source: path, name: "メモ" } }
      app = App.find_by!(service: "notes")
      assert_redirected_to app_operation_path(app, app.operations.sole)
    end
  end

  test "稼働中のものを追加すると玄関に戻る" do
    source = create_live_source
    @units["notes"] = { "ActiveState" => "active", "WorkingDirectory" => work.join("notes-live").to_s, "Environment" => "PORT=3301" }

    with_source_directories(work) { post apps_path, params: { app: { source: source, name: "メモ" } } }

    assert_redirected_to root_path
    assert App.find_by!(service: "notes").added?
  end

  test "ジョブだけのサービスが同じ運用フォルダにあっても、稼働中のものを追加できる" do
    source = create_live_source
    @units["notes"] = { "ActiveState" => "active", "WorkingDirectory" => work.join("notes-live").to_s, "Environment" => "PORT=3301" }
    @units["notes_jobs"] = { "ActiveState" => "active", "WorkingDirectory" => work.join("notes-live").to_s }

    with_source_directories(work) do
      get new_app_path(source: source)
      assert_select ".facts__value", text: "3301"

      post apps_path, params: { app: { source: source, name: "メモ" } }
    end

    assert App.find_by!(service: "notes").added?
  end

  test "まだ動いていないものを追加すると進み具合を表示する" do
    source = create_source
    with_source_directories(work) { post apps_path, params: { app: { source: source, name: "メモ" } } }

    app = App.find_by!(service: "notes")
    assert_redirected_to app_operation_path(app, app.operations.sole)
    follow_redirect!
    assert_select "[data-controller=refresh]"
  end

  test "追加できないものや、一覧にないフォルダは追加しない" do
    source = create_source(files: { "package.json" => "{}" })

    with_source_directories(work) do
      assert_no_difference -> { App.count } do
        post apps_path, params: { app: { source: source, name: "メモ" } }
        assert_redirected_to new_app_path

        post apps_path, params: { app: { source: "/etc", name: "メモ" } }
        assert_response :not_found
      end
    end
    assert_nil launched_command
  end

  test "名前と表示を変える" do
    get edit_app_path(apps(:shopping))
    assert_response :success

    patch app_path(apps(:shopping)), params: { app: { name: "買い物", hidden: "1", seed_on_upgrade: "1" } }
    assert_equal [ "買い物", true, true ], apps(:shopping).reload.values_at(:name, :hidden, :seed_on_upgrade)

    patch app_path(apps(:shopping)), params: { app: { name: "" } }
    assert_response :unprocessable_entity
    assert_select ".flash--alert", text: "表示名を入力してください"
    assert_select "title", text: "買い物の設定 - 玄関"
  end

  test "bin/update-live の説明は、それを使うことがあるものにだけ出す" do
    get edit_app_path(apps(:shopping))
    assert_select ".section__note", text: /bin\/update-live/

    apps(:shopping).standard!
    get edit_app_path(apps(:shopping))
    assert_select ".section__note", text: /bin\/update-live/, count: 0
  end

  test "一覧から外すと設定が消えることを知らせる" do
    get edit_app_path(apps(:shopping))

    assert_select ".section__note", text: /シードの投入など）は消えます/
    assert_select "button[data-turbo-confirm*='シードの投入などの設定は消えます']", text: "一覧から外す"
  end

  test "一覧から外してもサービスには触れない" do
    delete app_path(apps(:shopping))

    assert_redirected_to apps_path
    assert_not App.exists?(service: "shopping")
    assert_no_command "systemctl", "--user", "stop"
  end
end
