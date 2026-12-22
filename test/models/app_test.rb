require "test_helper"

class AppTest < ActiveSupport::TestCase
  test "起動・停止・再起動" do
    app = apps(:shopping)

    assert app.start.completed?
    assert_command "systemctl", "--user", "start", "shopping.service"
    assert app.stop.completed?
    assert_command "systemctl", "--user", "stop", "shopping.service"
    assert app.restart.completed?
    assert_command "systemctl", "--user", "restart", "shopping.service"
  end

  test "genkan 自身は停止できず、再起動は終わるのを待たない" do
    app = apps(:genkan)

    assert_raises(Command::Failed) { app.stop }
    assert_no_command "systemctl", "--user", "stop"

    app.restart
    assert_command "systemctl", "--user", "restart", "--no-block", "genkan.service"
  end

  test "systemctl の失敗を記録する" do
    @failing_command = "start shopping"

    operation = apps(:shopping).start
    assert operation.failed?
    assert_equal "失敗の理由", operation.message
  end

  test "稼働中のものは、サービスに触れずに追加する" do
    create_live_source
    @units["notes"] = { "ActiveState" => "active", "WorkingDirectory" => work.join("notes-live").to_s, "Environment" => "PORT=3301" }

    app = add_source("メモ")

    assert app.added?
    assert app.custom?
    assert_equal [ "メモ", "notes", 2 ], [ app.name, app.service, app.position ]
    assert_nil launched_command
    assert_no_command "systemctl", "--user", "restart"
  end

  test "まだ動いていないものは、標準手順で用意してから追加する" do
    path = create_source
    app = add_source("メモ")
    operation = app.operations.sole

    assert_not app.added?
    assert_equal [ path.to_s, "master", "#{path}-live", "notes", "7202", "/usr/bin/mise" ], launched_command.last(6)
    assert launched_command.any? { it.end_with?("script/setup-standard") }

    finish operation
    assert app.reload.added?
  end

  test "失敗した追加はやり直せる" do
    create_source
    app = add_source("メモ")
    finish app.operations.sole, 1
    assert_not app.reload.added?

    @units["notes"] = { "ActiveState" => "failed" }
    assert_equal app, add_source("メモ")
    assert_equal 2, app.operations.count
  end

  test "bin/setup-live があれば、それを開発用フォルダで実行する" do
    path = create_source(files: { "bin/setup-live" => "" })
    add_source "メモ"

    assert_equal %w[ /usr/bin/mise exec -- bin/setup-live ], launched_command.last(4)
    assert_includes @commands.find { it.first == "systemd-run" }, "--working-directory=#{path}"
  end

  test "並び順を変える" do
    apps(:genkan).move_to 0
    assert_equal apps(:genkan, :shopping), App.ordered.to_a

    apps(:genkan).move_to 99
    assert_equal apps(:shopping, :genkan), App.ordered.to_a
  end

  private
    def add_source(name)
      with_source_directories(work) { App.add(Source.all.find { it.service == "notes" }, name: name) }
    end

    def finish(operation, code = 0)
      operation.send(:status_path).write(code.to_s)
      operation.settle
    end
end
