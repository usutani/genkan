require "test_helper"

class App::UpgradableTest < ActiveSupport::TestCase
  setup do
    @source = create_live_source(files: { "bin/update-live" => "" })
    @upstream = work.join("upstream")
    @units["notes"] = { "ActiveState" => "active", "WorkingDirectory" => work.join("notes-live").to_s, "Environment" => "PORT=7201" }
    @app = App.create!(name: "メモ", service: "notes", source_path: @source.to_s, procedure: "custom", added_at: Time.current)
  end

  test "最新なら何もない" do
    assert_empty @app.pending_commits
    assert_empty @app.incoming_commits
    assert_equal 0, @app.pending_count
    assert_not @app.pullable?
  end

  test "手元のコミットだけを反映する" do
    commit @source, "手元の変更"

    assert_equal [ "手元の変更" ], @app.pending_commits.map(&:subject)
    @app.upgrade
    assert_not_includes launched_command, "--pull"
    assert_equal %w[ -- /usr/bin/mise exec -- bin/update-live ], launched_command.last(5)
  end

  test "GitHub のコミットは、確かめたところまでを取り込んで反映する" do
    sha = commit(@upstream, "クラウドの変更")
    assert @app.fetch
    commit @upstream, "確認したあとの変更"

    assert_equal [ "クラウドの変更" ], @app.incoming_commits.map(&:subject)
    assert_equal 1, @app.pending_count
    @app.upgrade
    assert_equal [ "--pull", sha ], launched_command[launched_command.index("--pull"), 2]
  end

  test "コミットしていない変更があれば取り込まない" do
    commit @upstream, "クラウドの変更"
    @app.fetch
    @source.join("Gemfile.lock").write("変更中")

    assert_match "コミットしていない変更", @app.pull_blocker
    @app.upgrade
    assert_not_includes launched_command, "--pull"
  end

  test "別のブランチで作業中なら、変更があっても取り込む" do
    commit @upstream, "クラウドの変更"
    @app.fetch
    git @source, "switch", "-qc", "topic"
    @source.join("Gemfile.lock").write("変更中")

    assert_nil @app.pull_blocker
    assert @app.pullable?
  end

  test "両方に別のコミットがあれば取り込まない" do
    commit @upstream, "クラウドの変更"
    commit @source, "手元の変更", { "other.txt" => "x" }
    @app.fetch

    assert_match "両方", @app.pull_blocker
    assert_equal [ "手元の変更" ], @app.pending_commits.map(&:subject)
  end

  test "GitHub につながらなければ false" do
    @upstream.rename work.join("gone")

    assert_not @app.fetch
  end

  test "標準手順では genkan のスクリプトで反映する" do
    @app.standard!
    @app.upgrade

    command = launched_command.drop(launched_command.index("--") + 1)
    assert command.first.end_with?("script/update-standard")
    assert_equal [ "master", work.join("notes-live").to_s, "notes", "7201", work.join("notes-live/storage/production.sqlite3").to_s ], command[1..5]
  end

  test "bin/update-live がなければ更新できない" do
    @source.join("bin/update-live").delete

    assert_not @app.upgradable?
    assert_raises(Command::Failed) { @app.upgrade }
  end

  test "最後の更新が失敗していれば分かる" do
    failed = @app.operations.create!(kind: "upgrade", status: "failed")
    assert_equal failed, @app.failed_upgrade

    @app.operations.create!(kind: "upgrade", status: "completed")
    assert_nil @app.failed_upgrade
  end
end
