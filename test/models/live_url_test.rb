require "test_helper"

class LiveUrlTest < ActiveSupport::TestCase
  setup do
    live = work.join("genkan-live").tap(&:mkpath)
    live.join(".git").write "gitdir: /home/me/Work/genkan/.git/worktrees/genkan-live"
    @units["genkan"] = { "ActiveState" => "active", "WorkingDirectory" => live.to_s, "Environment" => "PORT=7101" }
    Unit.any_instance.stubs(:healthy?).returns(true)
    Tailnet.stubs(:ports).returns([ 47101 ])
  end

  test "運用環境が開ければ、URL を返す" do
    assert_nil LiveUrl.new.problem
    assert_equal "https://pc.example.ts.net:47101/", LiveUrl.new.to_s
  end

  test "運用環境がない" do
    @units.delete "genkan"

    assert_match "bin/setup-live", LiveUrl.new.problem
  end

  test "サービスに PORT がない" do
    @units["genkan"].delete "Environment"

    assert_match "PORT", LiveUrl.new.problem
  end

  test "停止中" do
    @units["genkan"]["ActiveState"] = "inactive"

    assert_match "動いていません", LiveUrl.new.problem
  end

  test "動いていても応答しない" do
    Unit.any_instance.stubs(:healthy?).returns(false)

    assert_match "応答がありません", LiveUrl.new.problem
  end

  test "Tailscale に接続していない" do
    Tailnet.stubs(:connected?).returns(false)

    assert_match "Tailscale に接続していません", LiveUrl.new.problem
  end

  test "tailnet に公開されていない" do
    Tailnet.stubs(:ports).returns([])

    assert_match "公開されていません", LiveUrl.new.problem
  end
end
