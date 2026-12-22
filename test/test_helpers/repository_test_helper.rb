# 一時フォルダに本物の git リポジトリを作る。
#
#   work/upstream   GitHub の代わり
#   work/notes      開発用フォルダ
#   work/notes-live 普段使い用フォルダ（worktree）
module RepositoryTestHelper
  extend ActiveSupport::Concern

  GIT_ENV = { "GIT_AUTHOR_NAME" => "Test", "GIT_AUTHOR_EMAIL" => "test@example.com",
    "GIT_COMMITTER_NAME" => "Test", "GIT_COMMITTER_EMAIL" => "test@example.com", "GIT_CONFIG_GLOBAL" => "/dev/null" }

  included do
    teardown { @work&.rmtree }
  end

  private
    def work
      @work ||= Pathname(Dir.mktmpdir("genkan")).realpath
    end

    def git(path, *arguments)
      output, status = Open3.capture2e(GIT_ENV, "git", *arguments, chdir: path.to_s)
      assert status.success?, output
      output.strip
    end

    def commit(path, message, files = { "file.txt" => message })
      files.each do |name, content|
        path.join(name).dirname.mkpath
        path.join(name).write(content)
      end
      git path, "add", "-A"
      git path, "commit", "-qm", message
      git path, "rev-parse", "HEAD"
    end

    RAILS_FILES = {
      "bin/rails" => "", "Gemfile.lock" => "GEM\n  specs:\n    rails (8.1.0)\n    sqlite3 (2.1.0)\n",
      "config/database.yml" => <<~YAML
        default: &default
          adapter: sqlite3
          max_connections: <%= ENV.fetch("RAILS_MAX_THREADS") { 5 } %>
        production:
          primary:
            <<: *default
            database: storage/production.sqlite3
          queue:
            <<: *default
            database: storage/production_queue.sqlite3
      YAML
    }

    def create_source(name = "notes", files: {})
      work.join(name).tap do |path|
        path.mkpath
        git path, "init", "-q", "-b", "master"
        commit path, "最初のコミット", RAILS_FILES.merge(files)
      end
    end

    # GitHub に当たるリポジトリから clone し、普段使い用の worktree も作る
    def create_live_source(files: {})
      upstream = create_source("upstream", files: files)
      git work, "clone", "-q", upstream.to_s, "notes"
      git work.join("notes"), "worktree", "add", "-q", "--detach", "../notes-live", "master"
      work.join("notes")
    end

    def with_source_directories(*paths)
      original = ENV["GENKAN_SOURCE_DIRS"]
      ENV["GENKAN_SOURCE_DIRS"] = paths.join(":")
      yield
    ensure
      ENV["GENKAN_SOURCE_DIRS"] = original
    end
end
