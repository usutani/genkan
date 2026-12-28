require "test_helper"

class UnitTest < ActiveSupport::TestCase
  test "設定を読む" do
    unit = Unit.new("shopping")

    assert unit.running?
    assert_equal 3101, unit.port
    assert_equal Pathname("/home/me/Work/shopping-live"), unit.live_path
    assert_equal Pathname("/home/me/.local/share/shopping/production.sqlite3"), unit.database_path
  end

  test "DATABASE_PATH がなければ storage の下とみなす" do
    @units["notes"] = { "WorkingDirectory" => "/home/me/Work/notes-live", "Environment" => "PORT=7201" }

    assert_equal Pathname("/home/me/Work/notes-live/storage/production.sqlite3"), Unit.new("notes").database_path
  end

  test "空白を含む環境変数があっても読める" do
    @units["notes"] = { "Environment" => %("TITLE=My Notes" PORT=7201) }

    assert_equal({ "TITLE" => "My Notes", "PORT" => "7201" }, Unit.new("notes").environment)
  end

  test "改行やタブ、記号を含む環境変数も、元の値で読む" do
    @units["notes"] = { "Environment" => %q("KEY=1行目\n2行目" "TAB=a\tb" "BACKSLASH=a\\\\nb" "QUOTE=say \"hi\"" "DOLLAR=\$5" "SINGLE=it's" EMPTY= PORT=7201) }

    assert_equal({ "KEY" => "1行目\n2行目", "TAB" => "a\tb", "BACKSLASH" => "a\\nb", "QUOTE" => %(say "hi"), "DOLLAR" => "$5",
      "SINGLE" => "it's", "EMPTY" => "", "PORT" => "7201" }, Unit.new("notes").environment)
  end

  test "EnvironmentFile の値を、Environment の値より優先する" do
    work.join("app.env").write "DATABASE_PATH=/data/production.sqlite3\nSECRET=秘密\n"
    @units["notes"] = { "WorkingDirectory" => "/home/me/Work/notes-live", "Environment" => %(PORT=7201 DATABASE_PATH=/old.sqlite3 "TITLE=My Notes"),
      "EnvironmentFiles" => [ "#{work.join("missing.env")} (ignore_errors=yes)", "#{work.join("app.env")} (ignore_errors=no)" ] }
    unit = Unit.new("notes")

    assert_equal 7201, unit.port
    assert_equal Pathname("/data/production.sqlite3"), unit.database_path
    assert_equal [ "--setenv=PORT=7201", "--setenv=DATABASE_PATH=/old.sqlite3", "--setenv=TITLE=My Notes",
      "--property=EnvironmentFile=-#{work.join("missing.env")}", "--property=EnvironmentFile=#{work.join("app.env")}" ], unit.environment_options
  end

  test "EnvironmentFile を systemd と同じ書式で読む" do
    work.join("app.env").write <<~ENV
      # コメント
      ; これも
      PLAIN=one two\s
      DOUBLE="with \\"quotes\\" and $dollar"
      SINGLE='single # not comment'
      TRAILING=value # kept
      EMPTY=
      代入のない行
       INDENTED = spaced
    ENV
    file = Unit::EnvironmentFile.new("#{work.join("app.env")} (ignore_errors=no)")

    assert_equal({ "PLAIN" => "one two", "DOUBLE" => %(with "quotes" and $dollar), "SINGLE" => "single # not comment",
      "TRAILING" => "value # kept", "EMPTY" => "", "INDENTED" => "spaced" }, file.read)
  end

  test "EnvironmentFile の値を、systemd と同じくつなげて読む" do
    work.join("app.env").write <<~'ENV'
      DATABASE_PATH="/home/me/my data"/production.sqlite3
      QUOTES='one'"two" three
      CONTINUED=one\
      two
      DOUBLE="one\
      two"
      INNER=it's "quoted"
      LINES="one
      two"
      BLANK="one"\

      PORT=7201
      LAST=one\
    ENV
    file = Unit::EnvironmentFile.new("#{work.join("app.env")} (ignore_errors=no)")

    assert_equal({ "DATABASE_PATH" => "/home/me/my data/production.sqlite3", "QUOTES" => "onetwothree", "CONTINUED" => "onetwo",
      "DOUBLE" => "onetwo", "INNER" => %(it's "quoted"), "LINES" => "one\ntwo", "BLANK" => "one", "PORT" => "7201", "LAST" => "one" }, file.read)
  end

  test "存在しないサービス" do
    unit = Unit.new("missing")

    assert_not unit.exists?
    assert_equal "stopped", unit.status
    assert_nil unit.port
    assert_not unit.healthy?
  end

  test "起動の途中と失敗を区別する" do
    @units["shopping"]["ActiveState"] = "activating"
    assert_equal "starting", Unit.new("shopping").status

    @units["shopping"]["ActiveState"] = "failed"
    assert_equal "failed", Unit.new("shopping").status
  end

  test "異常終了して自動の再起動を待っている間は、起動中ではなく失敗とする" do
    %w[ auto-restart auto-restart-queued ].each do |sub_state|
      @units["shopping"].merge! "ActiveState" => "activating", "SubState" => sub_state

      assert_equal "failed", Unit.new("shopping").status
    end

    @units["shopping"].merge! "ActiveState" => "activating", "SubState" => "start"
    assert_equal "starting", Unit.new("shopping").status
  end

  test "まとめて調べるときは systemctl を1回だけ実行する" do
    assert_equal %w[ running stopped ], Unit.find_all(%w[ shopping genkan ]).map(&:status)
    assert_equal 1, @commands.size
  end

  test "HTTP でない応答が返っても落ちない" do
    server = TCPServer.new("127.0.0.1", 0)
    thread = Thread.new { server.accept.tap { it.write "SSH-2.0-dummy\r\n" }.close }
    @units["shopping"]["Environment"] = "PORT=#{server.addr[1]}"

    assert_not Unit.new("shopping").healthy?
  ensure
    thread&.kill
    server&.close
  end

  # 待つ時間が2倍になるため。時間を測らずに済むよう、返事をせずに切るサーバーで確かめる
  test "返事がなくても、問い合わせは1回だけ" do
    server = TCPServer.new("127.0.0.1", 0)
    requests = []
    thread = Thread.new { loop { server.accept.tap { requests << it.readpartial(4096) }.close } }
    @units["shopping"]["Environment"] = "PORT=#{server.addr[1]}"

    assert_not Unit.new("shopping").healthy?
    assert_equal 1, requests.size
  ensure
    thread&.kill
    server&.close
  end

  test "応答の本文やヘッダーが壊れていても、成功を返したかどうかで決まる" do
    HealthCheckTestHelper::BROKEN_HEADERS.each do |headers|
      { "200 OK" => true, "500 Internal Server Error" => false }.each do |status, healthy|
        with_health_check(http_response(status, headers)) do |port|
          @units["shopping"]["Environment"] = "PORT=#{port}"
          assert_equal healthy, Unit.new("shopping").healthy?, "#{status} #{headers}"
        end
      end
    end
  end
end
