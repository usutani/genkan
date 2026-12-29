require "test_helper"

class App::PublishableTest < ActiveSupport::TestCase
  setup do
    Dir.stubs(:home).returns(work.to_s)
    @app = apps(:shopping)
    @drop_in = work.join(".config/systemd/user/shopping.service.d/genkan.conf")
  end

  test "動作中なら、再起動せずに公開する" do
    assert @app.publish.completed?

    assert @app.published_by_genkan?
    assert_command "systemctl", "--user", "daemon-reload"
    assert_command "timeout", "30", "/usr/bin/tailscale", "serve", "--bg", "--yes", "--https=43101", "localhost:3101"
    assert_no_command "systemctl", "--user", "restart"
  end

  test "公開の設定に失敗しても、アプリを止めない" do
    @app.publish

    drop_in = @drop_in.read
    assert_includes drop_in, "tailscale serve --bg --yes --https=4${PORT} localhost:${PORT}"
    assert_ignores_failure drop_in, "ExecStartPost"
  end

  test "停止中なら、設定だけを置く" do
    @units["shopping"]["ActiveState"] = "inactive"

    assert @app.publish.completed?
    assert @drop_in.file?
    assert_no_command "timeout"
  end

  test "公開に失敗したら設定を残さない" do
    @failing_command = "serve --bg"

    operation = @app.publish
    assert operation.failed?
    assert_match "失敗の理由", operation.message
    assert_not @drop_in.dirname.exist?
  end

  test "公開をやめて再起動する" do
    @app.publish
    assert @app.unpublish.completed?

    assert_not @drop_in.dirname.exist?
    assert_command "/usr/bin/tailscale", "serve", "--https=43101", "off"
    assert_command "systemctl", "--user", "restart", "shopping.service"
  end

  test "ほかの drop-in には触れない" do
    @app.publish
    other = @drop_in.dirname.join("override.conf").tap { it.write "" }
    @app.unpublish

    assert other.file?
  end

  test "genkan 自身と標準手順のものは切り替えられない" do
    @units["genkan"] = { "ActiveState" => "active", "Environment" => "PORT=7101" }
    assert_raises(Command::Failed) { apps(:genkan).publish }

    @app.standard!
    assert @app.published_by_genkan?
    assert_raises(Command::Failed) { @app.publish }
    assert_raises(Command::Failed) { @app.unpublish }
  end
end
