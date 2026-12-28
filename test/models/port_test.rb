require "test_helper"

class PortTest < ActiveSupport::TestCase
  test "公開中、停止中のサービスのもの、待ち受け中のものを避ける" do
    create_live_source
    @units["notes"] = { "ActiveState" => "inactive", "WorkingDirectory" => work.join("notes-live").to_s, "Environment" => "PORT=7202" }
    Port.stubs(:free?).with(7203).returns(false)

    assert_equal 7204, Port.next_available
  end

  test "運用フォルダのない、停止中のサービスのものも避ける" do
    work.join("app.env").write "PORT=7203\n"
    @units["handmade"] = { "WorkingDirectory" => work.to_s, "Environment" => "PORT=7202" }
    @units["moved"] = { "WorkingDirectory" => work.join("moved-live").to_s, "EnvironmentFiles" => "#{work.join("app.env")} (ignore_errors=no)" }

    assert_equal 7204, Port.next_available
  end

  test "ポートと関係のないサービスの設定が変わっていても選べる" do
    @units["quoted"] = { "Environment" => %q("A=it's" "B=say \"hi" "C=\$HOME \`x\`" PORT=7202) }
    @units["unreadable"] = { "Environment" => "", "EnvironmentFiles" => [ "#{work} (ignore_errors=yes)", "/missing/app.env (ignore_errors=no)" ] }
    @units["named"] = { "Environment" => "PORT=http" }
    @units["masked"] = { "LoadState" => "masked", "Environment" => "" }

    assert_equal 7203, Port.next_available
  end
end
