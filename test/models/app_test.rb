require "test_helper"

class AppTest < ActiveSupport::TestCase
  test "稼働中のものは、用意する手順があっても、サービスに触れずに載せる" do
    create_live_source(files: { "bin/setup-live" => "" })

    [ "PORT=3301", "PORT=3301 GENKAN_PROCEDURE=standard" ].each do |environment|
      @units["notes"] = { "ActiveState" => "active", "WorkingDirectory" => work.join("notes-live").to_s, "Environment" => environment }
      app = with_source_directories(work) { App.add(Source.find(work.join("notes").to_s), name: "メモ") }

      assert app.added?
      assert app.operations.sole.completed?
      assert_nil launched_command
      app.destroy!
    end
  end

  test "起動・停止・再起動" do
    app = apps(:shopping)

    assert app.start.completed?
    assert_command "systemctl", "--user", "start", "shopping.service"
    assert app.stop.completed?
    assert_command "systemctl", "--user", "stop", "shopping.service"
    assert app.restart.completed?
    assert_command "systemctl", "--user", "restart", "shopping.service"
  end

  test "genkan 自身は停止できない" do
    assert_raises(Command::Failed) { apps(:genkan).stop }
    assert_no_command "systemctl", "--user", "stop"
  end

  test "genkan 自身は、道連れに止まらないように切り離して再起動する" do
    operation = apps(:genkan).restart
    assert operation.processing?
    assert_equal [ Rails.root.join("script/restart").to_s, "genkan" ], launched_command.last(2)
    assert_no_command "systemctl", "--user", "restart"

    finish operation
    assert operation.completed?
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

  test "サービスを作ったあとに失敗した追加も、同じポートで用意し直す" do
    path = create_source
    finish add_source("メモ").operations.sole, 1
    git path, "worktree", "add", "-q", "--detach", "../notes-live", "master"
    @units["notes"] = { "ActiveState" => "failed", "WorkingDirectory" => "#{path}-live", "Environment" => "PORT=7202 GENKAN_PROCEDURE=standard" }
    @commands.clear

    app = add_source("メモ")
    assert_not app.added?
    assert app.standard?
    assert launched_command.any? { it.end_with?("script/setup-standard") }
    assert_equal "7202", launched_command[-2]
  end

  test "bin/setup-live の追加が、サービスを作ったあとに失敗したら、もう一度実行する" do
    path = create_source(files: { "bin/setup-live" => "" })
    finish add_source("メモ").operations.sole, 1
    git path, "worktree", "add", "-q", "--detach", "../notes-live", "master"
    @units["notes"] = { "ActiveState" => "failed", "WorkingDirectory" => "#{path}-live", "Environment" => "PORT=3301" }
    @commands.clear

    assert_not add_source("メモ").added?
    assert_equal %w[ /usr/bin/mise exec -- bin/setup-live ], launched_command.last(4)
  end

  test "失敗した追加のあとに自分でサービスを作ったものは、触れずに追加する" do
    path = create_source
    finish add_source("メモ").operations.sole, 1
    git path, "worktree", "add", "-q", "--detach", "../notes-live", "master"
    @units["notes"] = { "ActiveState" => "active", "WorkingDirectory" => "#{path}-live", "Environment" => "PORT=3301" }
    @commands.clear

    assert add_source("メモ").added?
    assert_nil launched_command
  end

  test "続けて追加しても、別のポートを割り当てる" do
    create_source "books"
    create_source
    with_source_directories(work) do
      ports = %w[ books notes ].map do |service|
        App.add(Source.all.find { it.service == service }, name: service)
        launched_command[-2]
      end
      assert_equal %w[ 7202 7203 ], ports
    end
  end

  test "追加の途中に、別の場所にある同じ名前のものを追加しても、前の記録を書き換えない" do
    path = create_source
    app = add_source("メモ")
    work.join("other").mkpath
    FileUtils.cp_r path, work.join("other/notes")

    assert_raises(Operation::InProgress) { add_source("別のメモ", from: work.join("other")) }
    assert_equal [ "メモ", path.to_s ], [ app.reload.name, app.source_path ]
  end

  test "失敗した追加のポートは、また割り当てられる" do
    create_source
    finish add_source("メモ").operations.sole, 1

    assert_equal 7202, Port.next_available
  end

  test "開発フォルダを移したものを追加し直すと、前の記録を引き継ぐ" do
    create_live_source
    @units["notes"] = { "ActiveState" => "active", "WorkingDirectory" => work.join("notes-live").to_s, "Environment" => "PORT=3301" }
    app = add_source("メモ")
    app.update! seed_on_upgrade: true

    work.join("moved").mkpath
    work.join("notes").rename work.join("moved/notes")
    git work.join("moved/notes"), "worktree", "repair"

    assert_equal app, add_source("メモ", from: work.join("moved"))
    assert_equal work.join("moved/notes").to_s, app.reload.source_path
    assert app.seed_on_upgrade?
    assert_equal 2, app.operations.count
  end

  test "探す場所をシンボリックリンクに変えても、途中で失敗した追加を同じ記録でやり直す" do
    path = create_source
    work.join("links").mkpath
    work.join("links/notes").make_symlink path
    app = add_source("メモ")
    finish app.operations.sole, 1

    assert_equal app, add_source("メモ", from: work.join("links"))
    assert_equal path.to_s, app.reload.source_path
    assert_equal 2, app.operations.count
  end

  test "mise がなければ、理由を示して始めない" do
    create_source
    Command.stubs(:find).with("mise").returns(nil)

    assert_equal "mise が見つかりません", assert_raises(Command::Failed) { add_source("メモ") }.message
    assert_nil launched_command
  end

  test "bin/setup-live があれば、それを開発フォルダで実行する" do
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

  test "管理に出ない追加の途中のものがあっても、見えている順番で動かす" do
    App.create!(name: "途中", service: "unfinished", source_path: "/unfinished", procedure: "standard", position: 1)
    apps(:genkan).update! position: 2

    apps(:shopping).move_to 1
    assert_equal apps(:genkan, :shopping), App.added.ordered.to_a
    assert_equal [ 0, 1, 2 ], App.ordered.pluck(:position)
  end

  private
    def add_source(name, from: work)
      with_source_directories(from) { App.add(Source.all.find { it.service == "notes" }, name: name) }
    end

    def finish(operation, code = 0)
      operation.send(:status_path).write(code.to_s)
      operation.settle
    end
end
