require "test_helper"

# script/ のスクリプトを、本物の git と、偽の mise・systemctl・tailscale で動かす。
class LiveScriptsTest < ActiveSupport::TestCase
  setup do
    @source = create_live_source
    @live = work.join("notes-live")
    @bin = work.join("bin").tap(&:mkpath)
    @calls = work.join("calls.log").tap { it.write "" }
    @database = work.join("production.sqlite3")
    SQLite3::Database.new(@database.to_s) { it.execute "CREATE TABLE notes (title TEXT)" }

    fake "systemctl"
    fake "tailscale"
    fake_mise
  end

  test "GitHub のコミットを手元の既定ブランチに早送りする" do
    sha = commit(work.join("upstream"), "クラウドの変更")
    git @source, "fetch", "-q"
    git @source, "switch", "-qc", "topic"

    assert run_script("upgrade", @source, "master", "--pull", sha, "--", "true")
    assert_equal sha, git(@source, "rev-parse", "master")
    assert_equal "topic", git(@source, "branch", "--show-current")
  end

  test "取り込みに失敗したら、反映は行わない" do
    sha = commit(work.join("upstream"), "クラウドの変更")
    commit @source, "手元の変更", { "other.txt" => "x" }
    git @source, "fetch", "-q"

    assert_not run_script("upgrade", @source, "master", "--pull", sha, "--", "touch", work.join("reflected"))
    assert_not work.join("reflected").exist?
  end

  test "更新の前にバックアップを取り、新しいコミットで再起動する" do
    sha = commit(@source, "変更")

    with_health_check do |port|
      assert update(port)
    end
    assert_equal sha, git(@live, "rev-parse", "HEAD")
    assert_equal 1, work.join("backups").children.size
    assert_match "systemctl --user restart notes", @calls.read
    assert_no_match "db:seed", @calls.read
  end

  test "頼まれたときだけ、再起動のあとにシードを投入する" do
    with_health_check do |port|
      assert update(port, "--seed")
    end
    assert_match(/db:prepare.*restart notes.*db:seed/m, @calls.read)
  end

  test "シードに失敗しても新しいコードで動かし、更新は失敗にする" do
    sha = commit(@source, "変更")
    fake_mise "db:seed" => "exit 1"

    with_health_check do |port|
      assert_not update(port, "--seed")
    end
    assert_equal sha, git(@live, "rev-parse", "HEAD")
    assert_match(/db:prepare.*restart notes.*db:seed/m, @calls.read)
  end

  test "ビルドに失敗したら、元のコミットとアセットに戻して起動し直す" do
    before = git(@live, "rev-parse", "HEAD")
    @live.join("public/assets").mkpath
    @live.join("public/assets/.manifest.json").write "前のアセット"
    git @source, "config", "core.excludesFile", exclude("/public/assets")
    commit @source, "壊れた変更"
    fake_mise "assets:precompile" => "echo 新しいアセット > public/assets/.manifest.json; exit 1"

    assert_not update(1)
    assert_equal before, git(@live, "rev-parse", "HEAD")
    assert_equal "前のアセット", @live.join("public/assets/.manifest.json").read
    assert_match "systemctl --user try-restart notes", @calls.read
    assert_no_match(/db:prepare|--user restart/, @calls.read)
  end

  test "ビルドの途中で止められても、元のコミットに戻す" do
    before = git(@live, "rev-parse", "HEAD")
    commit @source, "変更"
    fake_mise "bundle install" => "sleep 10"

    interrupt("bundle install") { spawn_script "update-standard", *update_arguments(1) }
    assert_equal before, git(@live, "rev-parse", "HEAD")
    assert_empty git(@live, "status", "--porcelain")
  end

  test "切り離した操作は、止められてもコマンドの後始末を待ち、結果を残す" do
    @bin.join("command").write "#!/bin/sh\ntrap 'sleep 0.3; echo cleaned >> #{@calls}; exit 3' TERM\necho started >> #{@calls}\nsleep 10 & wait\n"
    @bin.join("command").chmod 0o755

    interrupt("started") { spawn_script "detached", work.join("status"), @bin.join("command") }
    assert_match "cleaned", @calls.read
    assert_equal "3", work.join("status").read
  end

  test "gem のインストールで Gemfile.lock を書き直させない" do
    fake_mise "bundle install" => "echo frozen=$BUNDLE_FROZEN >> #{@calls}"

    with_health_check { |port| assert update(port) }
    assert_match "frozen=true", @calls.read
  end

  test "DB がなければ、空のバックアップを作らずに止める" do
    @database.delete

    assert_not update(1)
    assert_match "missing or empty", @output
    assert_not @database.exist?
    assert_not work.join("backups").exist?
  end

  test "アプリが別の DB を使っていれば、触れずに元のコミットに戻す" do
    before = git(@live, "rev-parse", "HEAD")
    commit @source, "DB の場所を変える"
    fake_mise "config/application" => "echo #{work.join("other.sqlite3")}"

    assert_not update(1)
    assert_match "the app uses #{work.join("other.sqlite3")}", @output
    assert_equal before, git(@live, "rev-parse", "HEAD")
    assert_no_match "db:prepare", @calls.read
  end

  test "普段使い用フォルダに変更があれば更新しない" do
    @live.join("file.txt").write "x"

    assert_not update(1)
    assert_not work.join("backups").exist?
  end

  test "途中で失敗した追加は、直したあとのコミットでやり直せる" do
    sha = commit(@source, "直した")

    with_health_check do |port|
      assert setup_standard(port)
    end
    assert_equal sha, git(@live, "rev-parse", "HEAD")
    unit = work.join(".config/systemd/user/notes.service").read
    assert_includes unit, "WorkingDirectory=#{@live}"
    assert_includes unit, "GENKAN_PROCEDURE=standard"
    assert_equal 0o600, work.join(".config/genkan/secrets/notes.env").stat.mode & 0o777
  end

  test "追加がシードで失敗したら、作りかけの DB を消し、やり直しでシードを投入できるようにする" do
    fake_mise "db:prepare" => "mkdir -p storage; touch storage/production.sqlite3 storage/production.sqlite3-wal; exit 1"

    assert_not setup_standard(1)
    assert_empty @live.glob("storage/*.sqlite3*")
  end

  test "前からある DB は、追加に失敗しても消さない" do
    create_database(@live.join("storage/production.sqlite3"), "普段使い")
    fake_mise "db:prepare" => "touch storage/production.sqlite3-wal; exit 1"

    assert_not setup_standard(1)
    assert_equal %w[ production.sqlite3 production.sqlite3-wal ], @live.glob("storage/*").map { it.basename.to_s }.sort
  end

  test "サービスを再起動する" do
    assert run_script("restart", "genkan")
    assert_equal "systemctl --user restart genkan\n", @calls.read
  end

  test "genkan 自身の更新も、アセットのビルドまでに失敗したら元のコミットに戻す" do
    before = git(@live, "rev-parse", "HEAD")
    commit @source, "壊れた変更", { "bin/rails" => "#!/bin/sh\necho \"rails $*\" >> #{@calls}\n[ $1 != assets:precompile ]\n" }
    git @source, "update-index", "--chmod=+x", "bin/rails"
    git @source, "commit", "-q", "--amend", "--no-edit"
    fake "bundle"

    assert_not update_live(1)
    assert_equal before, git(@live, "rev-parse", "HEAD")
    assert_match "systemctl --user try-restart genkan", @calls.read
    assert_no_match(/db:migrate|--user restart/, @calls.read)
  end

  test "genkan 自身の更新は、アセットのビルドのあとにマイグレーションをする" do
    sha = commit(@source, "変更", { "bin/rails" => "#!/bin/sh\necho \"rails $*\" >> #{@calls}\n" })
    git @source, "update-index", "--chmod=+x", "bin/rails"
    git @source, "commit", "-q", "--amend", "--no-edit"
    fake "bundle"

    with_health_check { |port| assert update_live(port), @output }
    assert_not_equal sha, git(@source, "rev-parse", "HEAD")
    assert_equal git(@source, "rev-parse", "HEAD"), git(@live, "rev-parse", "HEAD")
    assert_match(/assets:precompile.*db:migrate.*restart genkan/m, @calls.read)
  end

  test "普段使いのデータで開発用の DB を置き換え、作業中のファイルは変えない" do
    live = create_database(work.join("production.sqlite3"), "普段使い")
    development = create_database(@source.join("storage/development.sqlite3"), "開発")
    @source.join("db").mkpath
    @source.join("db/schema.rb").write "元の内容"
    fake "mise", "if [ \"$4\" = db:migrate ]; then echo 書き換え | tee db/schema.rb > db/queue_schema.rb; fi"

    assert run_script("pull-live", @source, live, development, @bin.join("mise")), @output
    assert_equal "普段使い", title_in(development)
    assert_equal "普段使い", title_in(live)
    assert_equal "開発", title_in(@source.glob("storage/development-before-pull-*.sqlite3").sole)
    assert_equal "元の内容", @source.join("db/schema.rb").read
    assert_not @source.join("db/queue_schema.rb").exist?
    assert_match "db:migrate", @calls.read
  end

  test "開発用の Rails が起動しなければ、DB を置き換えない" do
    live = create_database(work.join("production.sqlite3"), "普段使い")
    development = create_database(@source.join("storage/development.sqlite3"), "開発")
    fake "mise", "exit 1"

    assert_not run_script("pull-live", @source, live, development, @bin.join("mise"))
    assert_equal "開発", title_in(development)
  end

  private
    def create_database(path, title)
      path.dirname.mkpath
      SQLite3::Database.new(path.to_s) do |database|
        database.execute "CREATE TABLE IF NOT EXISTS notes (title TEXT)"
        database.execute "INSERT INTO notes VALUES (?)", [ title ]
      end
      path
    end

    def title_in(path)
      SQLite3::Database.new(path.to_s) { return it.get_first_value("SELECT title FROM notes") }
    end

    def fake(name, body = "")
      @bin.join(name).write "#!/bin/sh\necho \"#{name} $*\" >> #{@calls}\n#{body}\n"
      @bin.join(name).chmod 0o755
    end

    # 本体の DB の場所を答える mise。body には、引数の一部と、そのときに行うことを渡す
    def fake_mise(bodies = {})
      cases = { "config/application" => "echo #{@database}" }.merge(bodies).map { |arguments, body| "*\"#{arguments}\"*) #{body};;" }
      fake "mise", "case \"$*\" in\n#{cases.join("\n")}\nesac"
    end

    def exclude(pattern)
      work.join("exclude").tap { it.write pattern }.to_s
    end

    def update(port, *options)
      run_script "update-standard", *update_arguments(port), *options
    end

    def update_arguments(port)
      [ "master", @live, "notes", port, @database, work.join("backups"), @bin.join("mise") ]
    end

    # genkan 自身の bin/update-live を、notes を genkan に見立てて動かす
    def update_live(port)
      env = script_env.merge("LIVE_DIR" => @live.to_s, "DATABASE_PATH" => @database.to_s, "LIVE_PORT" => port.to_s)
      @output, status = Open3.capture2e(env, RbConfig.ruby, Rails.root.join("bin/update-live").to_s, chdir: @source.to_s)
      status.success?
    end

    def setup_standard(port)
      run_script "setup-standard", @source, "master", @live, "notes", port, @bin.join("mise")
    end

    def script_env
      { "HOME" => work.to_s, "PATH" => "#{@bin}:#{ENV["PATH"]}" }
    end

    def run_script(name, *arguments)
      @output, status = Open3.capture2e(script_env, RbConfig.ruby, Rails.root.join("script", name).to_s, *arguments.map(&:to_s), chdir: work.to_s)
      status.success?
    end

    def spawn_script(name, *arguments)
      spawn script_env, RbConfig.ruby, Rails.root.join("script", name).to_s, *arguments.map(&:to_s), chdir: work.to_s, pgroup: true, %i[ out err ] => File::NULL
    end

    # 記録に call が出たところで、systemd と同じように、スクリプトと子のプロセスをまとめて止める
    def interrupt(call)
      pid = yield
      Timeout.timeout(10) { sleep 0.05 until @calls.read.include?(call) }
      Process.kill "TERM", -pid
      Process.wait pid
    end

    # /up に 200 を返すだけのサーバー
    def with_health_check
      server = TCPServer.new("127.0.0.1", 0)
      thread = Thread.new do
        loop do
          client = server.accept
          client.readpartial(4096)
          client.write "HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
          client.close
        end
      end
      yield server.addr[1]
    ensure
      thread&.kill
      server&.close
    end
end
