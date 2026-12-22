require "test_helper"

class OperationTest < ActiveSupport::TestCase
  setup { @app = apps(:shopping) }

  test "すぐ終わる操作の成功と失敗を記録する" do
    assert @app.operations.perform("start") { }.completed?

    operation = @app.operations.perform("start") { raise Command::Failed, "起動できません" }
    assert operation.failed?
    assert_equal "起動できません", operation.message
  end

  test "同時に実行できる操作は1つだけ" do
    launch

    assert_raises(Operation::InProgress) { @app.restart }
    assert_no_command "systemctl", "--user", "restart"
  end

  test "別の自作アプリの操作は同時に実行できる" do
    launch

    assert apps(:genkan).restart.completed?
  end

  test "切り離した操作には genkan の環境変数を渡さない" do
    launch
    command = @commands.find { it.first == "systemd-run" }

    assert_equal %w[ PATH LANG ], command.grep(/\A--setenv=/).map { it[/=(\w+)=/, 1] }
    assert_not command.any? { it.include?("DATABASE_PATH") }
  end

  test "終了コードのファイルから結果を確定する" do
    operation = launch
    operation.settle
    assert operation.processing?

    status_file(operation).write("0")
    operation.settle
    assert operation.completed?
    assert operation.finished_at
  end

  test "0 以外の終了コードは失敗" do
    operation = launch
    status_file(operation).write("1")

    Operation.settle_all
    assert operation.reload.failed?
  end

  test "結果を残さずに止まっていたら失敗にして、次の操作をできるようにする" do
    operation = launch

    travel 1.minute do
      @units["genkan-operation-#{operation.id}"] = { "ActiveState" => "active" }
      operation.settle
      assert operation.processing?

      @units.delete "genkan-operation-#{operation.id}"
      assert @app.restart.completed?
      assert operation.reload.failed?
    end
  end

  test "切り離した実行を始められなければ失敗" do
    @failing_command = "systemd-run"

    assert launch.failed?
  end

  test "出力を読む" do
    operation = launch
    assert_nil operation.output

    status_file(operation).dirname.join("output.log").binwrite("== 更新\n\xFF")
    assert_equal "== 更新\n\uFFFD", operation.output
  end

  private
    def launch
      @app.operations.launch("upgrade", "true")
    end

    def status_file(operation)
      operation.send(:status_path)
    end
end
