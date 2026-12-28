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

  test "既定ブランチを別の worktree で開いていれば取り込まない" do
    commit @upstream, "クラウドの変更"
    @app.fetch
    git @source, "switch", "-qc", "topic"
    git @source, "worktree", "add", "-q", "../notes-review", "master"

    assert_match "別の worktree（#{work.join("notes-review")}）で開いています", @app.pull_blocker
    @app.upgrade
    assert_not_includes launched_command, "--pull"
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
    assert_equal RbConfig.ruby, command[0]
    assert command[1].end_with?("script/update-standard")
    assert_equal [ "master", work.join("notes-live").to_s, "notes", "7201", work.join("notes-live/storage/production.sqlite3").to_s ], command[2..6]
  end

  test "bin/update-live がなければ、DB を今の場所に置いたまま genkan のスクリプトで反映する" do
    @units["notes"]["Environment"] = "PORT=3001 DATABASE_PATH=/home/me/data/production.sqlite3"
    git @source, "rm", "-q", "bin/update-live"
    git @source, "commit", "-qm", "bin/update-live を消す"

    assert_not @app.own_upgrade_script?
    @app.upgrade

    assert_equal [ "/home/me/data/production.sqlite3", "/home/me/data/backups", "/usr/bin/mise" ], launched_command.last(3)
  end

  test "genkan のスクリプトには、サービスと同じ環境変数を渡す" do
    work.join("app.env").write "ADMIN_EMAIL=me@example.com"
    @units["notes"].merge! "Environment" => "PORT=7201 TITLE=x", "EnvironmentFiles" => "#{work.join("app.env")} (ignore_errors=no)"

    @app.standard!
    @app.upgrade
    assert_includes launch_options, "--setenv=TITLE=x"
    assert_includes launch_options, "--property=EnvironmentFile=#{work.join("app.env")}"
  end

  test "bin/update-live には、サービスの環境変数を渡さない" do
    @app.upgrade

    assert_not launch_options.any? { it.include?("PORT=") }
  end

  test "開発フォルダで開いている bin/update-live が、反映するコミットのものと違えば更新しない" do
    git @source, "switch", "-qc", "topic"
    commit @source, "作りかけ", { "bin/update-live" => "作りかけ" }
    assert_match "bin/update-live が、反映するコミットのものと違います", @app.upgrade_blocker
    assert_raises(Command::Failed) { @app.upgrade }
    assert_nil launched_command

    git @source, "switch", "-q", "master"
    assert_nil @app.upgrade_blocker
  end

  test "GitHub で bin/update-live が変わっていても、既定ブランチを開いていれば、取り込んでから実行できる" do
    commit @upstream, "更新の手順を変える", { "bin/update-live" => "新しい手順" }
    @app.fetch
    assert_nil @app.upgrade_blocker

    git @source, "switch", "-qc", "topic"
    assert_match "bin/update-live", App.find(@app.id).upgrade_blocker
  end

  test "サービスやフォルダがなければ、何が足りないかを示す" do
    @app.standard!
    @units["notes"]["Environment"] = "RAILS_ENV=production"
    assert_match "PORT の設定がありません", App.find(@app.id).upgrade_blocker

    @units.delete "notes"
    assert_match "運用環境のサービスかフォルダが見つかりません", App.find(@app.id).upgrade_blocker

    @source.rename work.join("moved")
    assert_match "開発フォルダか、その既定ブランチが見つかりません", App.find(@app.id).upgrade_blocker
  end

  test "既定ブランチが手元になければ更新しない" do
    git @source, "switch", "-qc", "topic"
    git @source, "branch", "-qD", "master"

    assert_match "既定ブランチが見つかりません", @app.upgrade_blocker
    assert_raises(Command::Failed) { @app.upgrade }
    assert_nil launched_command
  end

  test "設定していれば、シードも投入する" do
    @app.update! procedure: "standard", seed_on_upgrade: true
    @app.upgrade

    assert_equal "--seed", launched_command.last
  end

  test "GitHub で bin/update-live が消えていれば、その更新から genkan のスクリプトを使う" do
    git @upstream, "rm", "-q", "bin/update-live"
    git @upstream, "commit", "-qm", "bin/update-live を消す"
    assert @app.own_upgrade_script?

    @app.fetch
    @app = App.find(@app.id)
    assert_not @app.own_upgrade_script?
  end

  test "最後の更新が失敗していれば分かる" do
    failed = @app.operations.create!(kind: "upgrade", status: "failed")
    assert_equal failed, @app.failed_upgrade

    @app.operations.create!(kind: "upgrade", status: "completed")
    assert_nil @app.failed_upgrade
  end
end
