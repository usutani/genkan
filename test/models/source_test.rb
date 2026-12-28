require "test_helper"

class SourceTest < ActiveSupport::TestCase
  teardown { @link&.dirname&.rmtree }

  test "探す場所の直下にある Rails のリポジトリを候補にする" do
    create_live_source
    work.join("not-rails").mkpath

    assert_equal %w[ notes upstream ], sources.map(&:service)
  end

  test "既定の構成なら標準手順で追加できる" do
    create_source
    source = sources.sole

    assert source.addable?, source.problems.inspect
    assert source.standard?
    assert_equal "notes", source.name
    assert_equal 7202, source.port, "tailscale serve で使用中の 47201 を避ける"
  end

  test "bin/setup-live があれば専用手順を使う" do
    create_source files: { "bin/setup-live" => "", "package.json" => "{}" }

    assert_equal "custom", sources.sole.procedure
    assert sources.sole.addable?
    assert_nil sources.sole.port
  end

  test "稼働中のものは、探す場所の外にあっても候補にする" do
    source = create_live_source
    @units["notes"] = { "ActiveState" => "active", "WorkingDirectory" => work.join("notes-live").to_s, "Environment" => "PORT=3101" }

    with_source_directories("/no/such/directory") do
      candidate = Source.all.sole
      assert_equal source, candidate.path
      assert candidate.live?
      assert candidate.addable?
      assert_equal "custom", candidate.procedure
      assert_equal 3101, candidate.port
    end
  end

  test "同じ運用フォルダにサービスがいくつかあれば、PORT のあるものを選ぶ" do
    create_live_source
    add_live_units "notes-web" => "PORT=3001", "notes" => "", "notes_jobs" => ""

    source = sources.find(&:live?)
    assert_equal "notes-web", source.service
    assert_equal 3001, source.port
    assert source.addable?, source.problems.inspect
  end

  test "PORT のあるサービスがいくつかあれば、フォルダと同じ名前のものを選び、なければ名前順で選ぶ" do
    create_live_source
    add_live_units "notes-web" => "PORT=3003", "notes" => "PORT=3001", "admin-notes" => "PORT=3002"
    assert_equal "notes", sources.find(&:live?).service

    @units.delete "notes"
    assert_equal "admin-notes", sources.find(&:live?).service
  end

  test "どのサービスにも PORT がなければ、理由を付けて候補に残す" do
    create_live_source
    add_live_units "notes" => "", "notes_jobs" => ""

    assert_equal [ "サービスに PORT の設定がありません" ], sources.find(&:live?).problems
  end

  test "genkan が用意したサービスは標準手順と見分ける" do
    create_live_source
    @units["notes"] = { "WorkingDirectory" => work.join("notes-live").to_s, "Environment" => "PORT=7201 GENKAN_PROCEDURE=standard" }

    assert_equal "standard", sources.find(&:live?).procedure
  end

  test "追加済みのものは候補に出さない" do
    source = create_source
    apps(:shopping).update!(source_path: source.to_s)

    assert_empty sources
  end

  test "探す場所がシンボリックリンクでも、稼働中のものを1つの候補にする" do
    create_live_source
    add_live_units "notes" => "PORT=3301"

    source = linked_sources.find { it.service == "notes" }
    assert_equal %w[ notes upstream ], linked_sources.map(&:service)
    assert_equal link.join("notes"), source.path
    assert source.live?
    assert source.addable?, source.problems.inspect
  end

  test "追加済みのものは、どちらのパスで記録していても候補に出さない" do
    create_live_source
    add_live_units "notes" => "PORT=3301"

    [ work, link ].each do |directory|
      apps(:shopping).update!(source_path: directory.join("notes").to_s)
      assert_equal %w[ upstream ], sources.map(&:service)
      assert_equal %w[ upstream ], linked_sources.map(&:service)
    end
  end

  test "追加の途中のものは、記録したパスのまま候補にする" do
    create_live_source
    add_live_units "notes" => "PORT=3301"

    [ work, link ].each do |directory|
      app = App.create!(name: "メモ", service: "notes", source_path: directory.join("notes").to_s, procedure: "standard")
      @units["notes"]["Environment"] = "PORT=3301 GENKAN_PROCEDURE=standard"

      with_source_directories(link) do
        source = Source.find(app.source_path)
        assert_equal 1, Source.all.count { it.service == "notes" }
        assert_not source.live?
        assert source.addable?, source.problems.inspect
      end
      app.destroy!
    end
  end

  test "追加の途中のものでも、探す場所の外にあれば候補に出さない" do
    path = create_source
    App.create!(name: "メモ", service: "notes", source_path: path.to_s, procedure: "standard")

    with_source_directories("/no/such/directory") { assert_empty Source.all }
  end

  test "リポジトリのフォルダへのシンボリックリンクも、同じ候補にする" do
    source = create_source
    work.join("a-link").make_symlink source

    assert_equal [ source ], sources.map(&:path)

    apps(:shopping).update!(source_path: work.join("a-link").to_s)
    assert_empty sources
  end

  test "シンボリックリンクだけがあるリポジトリは、リンクの名前で候補にする" do
    source = create_source("My Notes")
    link.dirname.join("links").mkpath
    link.dirname.join("links/notes").make_symlink source

    with_source_directories(link.dirname.join("links")) do
      assert_equal "notes", Source.all.sole.service
      assert Source.all.sole.addable?
    end
  end

  test "開発フォルダがなくなった追加済みのものがあっても、一覧を出す" do
    create_source
    work.join("loop").make_symlink work.join("loop")
    apps(:shopping).update!(source_path: work.join("gone").to_s)
    apps(:genkan).update!(source_path: work.join("loop").to_s)

    assert_equal %w[ notes ], sources.map(&:service)
  end

  test "追加できない理由を示す" do
    lock = "GEM\n  specs:\n    pg (1.5.0)\n    redis (5.0.0)\n"
    create_source files: { "Gemfile.lock" => lock, "package.json" => "{}", "config/database.yml" => "production:\n  adapter: postgresql\n" }

    assert_equal [ "PostgreSQL を使っています", "Redis を使っています", "SQLite 以外のデータベースを使っています", "Node.js のビルドが必要です（package.json）" ], sources.sole.problems
  end

  test "DB が storage の外にあると追加できない" do
    create_source files: { "config/database.yml" => "production:\n  adapter: sqlite3\n  database: db/production.sqlite3\n" }

    assert_equal [ "データベースが storage/ の下にありません" ], sources.sole.problems
  end

  test "database.yml には genkan の環境変数を見せない" do
    create_source files: { "config/database.yml" => %(production:\n  adapter: sqlite3\n  database: <%= ENV.fetch("DATABASE_PATH", "storage/production.sqlite3") %>\n) }
    ENV["DATABASE_PATH"] = "/genkan/production.sqlite3"

    assert sources.sole.addable?
  ensure
    ENV.delete "DATABASE_PATH"
  end

  test "同じ名前のサービスがあると追加できない" do
    create_source "shopping"
    apps(:shopping).destroy!

    assert_includes sources.sole.problems, "同じ名前のサービスがすでにあります"
  end

  test "サービス名に使えないフォルダ名は追加できない" do
    create_source "My Notes"

    assert_not sources.sole.addable?
  end

  test "鍵がなければ知らせる" do
    create_source files: { "config/credentials.yml.enc" => "x" }
    assert_equal 1, sources.sole.warnings.size

    work.join("notes/config/master.key").write("x")
    assert_empty sources.sole.warnings
  end

  test "一覧にないフォルダは見つからない" do
    create_source

    with_source_directories(work) do
      assert_raises(ActiveRecord::RecordNotFound) { Source.find("/etc") }
    end
  end

  private
    def sources
      with_source_directories(work) { Source.all }
    end

    # work へのシンボリックリンク
    def link
      @link ||= Pathname(Dir.mktmpdir("genkan-link")).realpath.join("Work").tap { it.make_symlink work }
    end

    def linked_sources
      with_source_directories(link) { Source.all }
    end

    def add_live_units(environments)
      environments.each { |name, environment| @units[name] = { "WorkingDirectory" => work.join("notes-live").to_s, "Environment" => environment } }
    end
end
