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

  test "バックアップの途中で失敗したら、書きかけをバックアップとして残さない" do
    fill_disk_while_copying

    assert_not update(1)
    assert_empty work.join("backups").children
    assert_no_match "bundle install", @calls.read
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

  test "運用フォルダに変更があれば更新しない" do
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

  test "公開の設定に失敗しても、アプリを止めない" do
    with_health_check do |port|
      assert setup_standard(port), @output
    end

    assert_ignores_failure work.join(".config/systemd/user/notes.service").read, "ExecStartPost"
  end

  test "運用フォルダを rm で消したあとも、追加し直せる" do
    sha = git(@source, "rev-parse", "master")
    @live.rmtree

    with_health_check do |port|
      assert setup_standard(port), @output
    end
    assert_equal sha, git(@live, "rev-parse", "HEAD")
  end

  test "genkan 自身の運用フォルダを rm で消したあとも、用意し直せる" do
    @source.join("bin/rails").chmod 0o755
    sha = commit(@source, "用意", { "bin/rails" => "#!/bin/sh\n", "bin/setup-live" => Rails.root.join("bin/setup-live").read })
    fake "bundle"
    fake "loginctl"
    @live.rmtree

    with_health_check do |port|
      assert setup_live(port), @output
    end
    assert_equal sha, git(@live, "rev-parse", "HEAD")
  end

  test "追加は、/up の本文やヘッダーが壊れていても、成功を返せば終わる" do
    HealthCheckTestHelper::BROKEN_HEADERS.each do |headers|
      with_health_check(http_response("200 OK", headers)) { |port| assert setup_standard(port), @output }
    end
  end

  test "公開用のホスト名を拒否されたら、応答が壊れていても警告して続ける" do
    fake "tailscale", %(echo '{"Self":{"DNSName":"pc.example.ts.net."}}')

    HealthCheckTestHelper::BROKEN_HEADERS.each do |headers|
      with_health_check(root: http_response("403 Forbidden", headers)) { |port| assert setup_standard(port), @output }
      assert_match "Warning: the app rejected the host pc.example.ts.net.", @output
    end
  end

  test "追加がシードで失敗したら、作りかけの DB を消し、やり直しでシードを投入できるようにする" do
    fake_mise "db:prepare" => "mkdir -p storage; touch storage/production.sqlite3 storage/production.sqlite3-wal; exit 1"

    assert_not setup_standard(1)
    assert_empty @live.glob("storage/*.sqlite3*")
  end

  test "前からある DB は、追加に失敗しても消さない" do
    create_database(@live.join("storage/production.sqlite3"), "運用")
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

  test "genkan 自身の更新も、バックアップの途中で失敗したら、書きかけを残さない" do
    fill_disk_while_copying

    assert_not update_live(1)
    assert_empty work.join("backups").children
  end

  test "運用データで開発 DB を置き換え、作業中のファイルは変えない" do
    live = create_database(work.join("production.sqlite3"), "運用")
    development = create_database(@source.join("storage/development.sqlite3"), "開発")
    create_database Pathname("#{development}.pull-tmp.tmp"), "前に強制終了したときの残り"
    @source.join("db").mkpath
    @source.join("db/schema.rb").write "元の内容"
    fake "mise", "if [ \"$4\" = db:migrate ]; then echo 書き換え | tee db/schema.rb > db/queue_schema.rb; fi"

    assert run_script("pull-live", @source, live, development, @bin.join("mise")), @output
    assert_equal "運用", title_in(development)
    assert_equal "運用", title_in(live)
    assert_equal "開発", title_in(@source.glob("storage/development-before-pull-*.sqlite3").sole)
    assert_equal "元の内容", @source.join("db/schema.rb").read
    assert_not @source.join("db/queue_schema.rb").exist?
    assert_match "db:migrate", @calls.read
  end

  test "開発 DB を残す途中で失敗したら、書きかけを残さず、DB を置き換えない" do
    live = create_database(work.join("production.sqlite3"), "運用")
    development = create_database(@source.join("storage/development.sqlite3"), "開発")
    fake "mise"
    fill_disk_while_copying

    assert_not run_script("pull-live", @source, live, development, @bin.join("mise"))
    assert_equal "開発", title_in(development)
    assert_equal [ development ], development.dirname.children
  end

  test "開発環境の Rails が起動しなければ、DB を置き換えない" do
    live = create_database(work.join("production.sqlite3"), "運用")
    development = create_database(@source.join("storage/development.sqlite3"), "開発")
    fake "mise", "exit 1"

    assert_not run_script("pull-live", @source, live, development, @bin.join("mise"))
    assert_equal "開発", title_in(development)
  end

  test "バックアップの内容に戻し、今のデータを残す" do
    prepare_restore

    with_health_check { |port| assert restore(port), @output }
    assert_equal "過去", title_in(@database)
    assert_equal "現在", title_in(saved_databases.sole)
    assert_equal @backup_content, @backup.binread
    assert_match(/db:prepare.*stop notes.*start notes/m, @calls.read)
    assert_empty temporary_files
  end

  test "sqlite3 の設定ファイルで表示を変えていても、バックアップの内容に戻す" do
    prepare_restore
    work.join("sqlite3").mkpath
    work.join("sqlite3/sqliterc").write ".headers on\n.mode box\n"

    with_health_check { |port| assert restore(port), @output }
    assert_equal "過去", title_in(@database)
  end

  test "コピーのマイグレーションに失敗したら、サービスを止めない" do
    prepare_restore "db:prepare" => "exit 1"

    assert_not restore(1)
    assert_equal "現在", title_in(@database)
    assert_no_match(/(stop|start) notes/, @calls.read)
    assert_empty temporary_files
  end

  test "アプリがコピーを使わなければ、マイグレーションをしない" do
    prepare_restore "config/application" => "echo #{@database}"

    assert_not restore(1)
    assert_equal "現在", title_in(@database)
    assert_no_match(/db:prepare|stop notes/, @calls.read)
  end

  test "起動に失敗したら、元のデータに戻して起動し直す" do
    prepare_restore
    fake "systemctl", "case \"$*\" in *start*) [ -e started ] || { touch started; exit 1; };; esac"

    assert_not restore(1)
    assert_equal "現在", title_in(@database)
    assert_equal 2, @calls.read.scan("--user start notes").size
    assert_empty temporary_files
  end

  test "差し替えたあとに止められても、元のデータに戻す" do
    prepare_restore
    fake "systemctl", "case \"$*\" in *start*) [ -e started ] || { touch started; sleep 10; };; esac"

    interrupt("--user start notes") { spawn_script "restore-live", *restore_arguments(1) }
    assert_equal "現在", title_in(@database)
    assert_empty temporary_files
  end

  test "ほかで開いている DB は差し替えず、-wal を消さない" do
    prepare_restore
    connection = SQLite3::Database.new(@database.to_s)
    connection.execute "PRAGMA journal_mode = WAL"
    connection.execute "INSERT INTO notes VALUES ('書いたばかり')"

    assert_not restore(1)
    assert_match "another process", @output
    assert work.join("production.sqlite3-wal").exist?
    assert_equal 2, connection.get_first_value("SELECT count(*) FROM notes")
    assert_match "--user start notes", @calls.read
  ensure
    connection&.close
  end

  test "利用者が止めていたサービスは、起動しない" do
    prepare_restore
    fake "systemctl", "case \"$*\" in *show*) echo inactive;; esac"

    assert restore(1), @output
    assert_equal "過去", title_in(@database)
    assert_no_match "--user start", @calls.read
  end

  test "今の DB が壊れていても戻せる。壊れたバックアップには戻さない" do
    prepare_restore
    damage @database

    with_health_check { |port| assert restore(port), @output }
    assert_equal "過去", title_in(@database)
    assert_equal 1, saved_databases.size

    damage @backup
    assert_not restore(1)
    assert_equal "過去", title_in(@database)
  end

  test "復元前のデータは10件を残し、戻した内容のファイルは古くても残す" do
    @backup = work.join("backups/before-restore-20200101-000000.sqlite3")
    prepare_restore
    11.times { work.join("backups/before-restore-20210101-0000#{it.to_s.rjust(2, "0")}.sqlite3").write "" }

    with_health_check { |port| assert restore(port), @output }
    assert_equal 11, saved_databases.size
    assert @backup.exist?
  end

  private
    def prepare_restore(bodies = {})
      @backup ||= work.join("backups/2026-12-01.sqlite3")
      create_database @backup, "過去"
      SQLite3::Database.new(@database.to_s) { it.execute "INSERT INTO notes VALUES ('現在')" }
      @backup_content = @backup.binread
      fake_mise({ "config/application" => "echo ${DATABASE_URL#sqlite3:}" }.merge(bodies))
    end

    def restore(port)
      run_script "restore-live", *restore_arguments(port)
    end

    def restore_arguments(port)
      [ @backup, @live, "notes", port, @database, work.join("backups"), @bin.join("mise") ]
    end

    def saved_databases
      work.glob("backups/before-restore-*.sqlite3")
    end

    def temporary_files
      work.glob("**/*.restore-tmp*")
    end

    # 表の中身のページを壊す
    def damage(path)
      path.open("r+b") { |file| file.seek(4096) && file.write("x" * 4096) }
    end

    # ディスクがいっぱいになったときと同じく、書きかけを残して失敗する sqlite3
    def fill_disk_while_copying
      fake "sqlite3", %q(path=${2#*\\'}; path=${path%\\'*}; echo partial > "$path"; echo partial > "$path-journal"; exit 13)
    end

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

    # genkan 自身の bin/setup-live の写しを、notes を genkan に見立てて動かす
    def setup_live(port)
      env = script_env.merge("LIVE_DIR" => @live.to_s, "LIVE_PORT" => port.to_s, "USER" => "user")
      @output, status = Open3.capture2e(env, RbConfig.ruby, @source.join("bin/setup-live").to_s, chdir: @source.to_s)
      status.success?
    end

    def setup_standard(port)
      run_script "setup-standard", @source, "master", @live, "notes", port, @bin.join("mise")
    end

    def script_env
      { "HOME" => work.to_s, "XDG_CONFIG_HOME" => work.to_s, "PATH" => "#{@bin}:#{ENV["PATH"]}" }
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
end
