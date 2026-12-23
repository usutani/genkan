require "test_helper"

class Apps::UpgradesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @source = create_live_source(files: { "bin/update-live" => "" })
    @units["shopping"]["WorkingDirectory"] = work.join("notes-live").to_s
    @app = apps(:shopping)
    @app.update! source_path: @source.to_s
  end

  test "GitHub のコミットに印を付けて並べる" do
    commit work.join("upstream"), "クラウドの変更"
    get new_app_upgrade_path(@app)

    assert_select ".commit", 1
    assert_select ".commit__badge", text: "GitHub"
    assert_select "button", text: "更新する"
  end

  test "取り込めない理由を示し、手元のコミットだけで更新できる" do
    commit work.join("upstream"), "クラウドの変更"
    @source.join("Gemfile.lock").write("変更中")
    get new_app_upgrade_path(@app)

    assert_select ".flash--alert", text: /コミットしていない変更/
    assert_select ".commit--blocked", 1
    assert_select "button", text: "手元のコミットだけで更新する"
  end

  test "GitHub につながらなければ知らせる" do
    work.join("upstream").rename work.join("gone")
    get new_app_upgrade_path(@app)

    assert_select ".flash--alert", text: /確かめられませんでした/
  end

  test "更新できない理由を示し、押せないようにする" do
    @source.rename work.join("moved")
    get new_app_upgrade_path(@app)

    assert_select ".flash--alert", text: /開発用フォルダ/
    assert_select "button[disabled]", text: "更新する"
    assert_select "p", text: /最新です/, count: 0
  end

  test "更新を始めて、実行中は二重に始めない" do
    post app_upgrade_path(@app)
    assert_redirected_to app_operation_path(@app, @app.operations.last)

    assert_no_difference -> { @app.operations.count } do
      post app_upgrade_path(@app)
    end
    assert_match "実行中", flash[:alert]
  end
end
