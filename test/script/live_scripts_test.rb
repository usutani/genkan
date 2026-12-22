require "test_helper"

# script/ のスクリプトを、本物の git と、偽の mise・systemctl・tailscale で動かす。
class LiveScriptsTest < ActiveSupport::TestCase
  setup do
    @source = create_live_source
    @live = work.join("notes-live")
    @bin = work.join("bin").tap(&:mkpath)
    @calls = work.join("calls.log").tap { it.write "" }
    SQLite3::Database.new(work.join("production.sqlite3").to_s) { it.execute "CREATE TABLE notes (title TEXT)" }

    fake "systemctl"
    fake "tailscale"
    fake "mise"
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

  test "頼まれたときだけ、マイグレーションのあとにシードを投入する" do
    with_health_check do |port|
      assert update(port, "--seed")
    end
    assert_match(/db:prepare.*db:seed.*restart notes/m, @calls.read)
  end

  test "ビルドに失敗したら、元のコミットに戻して再起動しない" do
    before = git(@live, "rev-parse", "HEAD")
    commit @source, "壊れた変更"
    fake "mise", "exit 1"

    assert_not update(1)
    assert_equal before, git(@live, "rev-parse", "HEAD")
    assert_no_match "restart", @calls.read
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

    def update(port, *options)
      run_script "update-standard", "master", @live, "notes", port, work.join("production.sqlite3"), work.join("backups"), @bin.join("mise"), *options
    end

    def setup_standard(port)
      run_script "setup-standard", @source, "master", @live, "notes", port, @bin.join("mise")
    end

    def run_script(name, *arguments)
      env = { "HOME" => work.to_s, "PATH" => "#{@bin}:#{ENV["PATH"]}" }
      @output, status = Open3.capture2e(env, RbConfig.ruby, Rails.root.join("script", name).to_s, *arguments.map(&:to_s), chdir: work.to_s)
      status.success?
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
