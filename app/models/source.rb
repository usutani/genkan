# 追加できる自作アプリの候補。探す場所の直下と、稼働中のサービスから見つける。
class Source
  NAME_FORMAT = /\A[a-z0-9][a-z0-9_-]*\z/
  EXTERNAL_SERVICES = { "pg" => "PostgreSQL", "mysql2" => "MySQL", "trilogy" => "MySQL", "redis" => "Redis" }

  attr_reader :path, :unit

  class << self
    # 追加済みのものは除く
    # シンボリックリンクを通すと同じフォルダが違うパスになるので、実際の場所で見分ける
    def all
      units = Unit.all.group_by { Repository.new(it.live_path).source_path&.realpath }.except(nil).to_h { |path, group| [ path, main_unit(path, group) ] }
      added, adding = App.all.partition(&:added?).map { |apps| apps.map { Pathname(it.source_path) }.index_by { real_path(it) } }

      # 追加の途中のものは、記録したパスのままにして、やり直すときに同じ記録を使う。稼働中のものは、実際の場所で記録する
      (repositories | units.keys).group_by { real_path(it) }.except(*added.keys).map do |folder, paths|
        new(adding[folder] || (units[folder] ? folder : paths.first), unit: units[folder])
      end.sort_by(&:service)
    end

    # 一覧にあるものだけを対象にし、画面から任意のフォルダを指定できないようにする
    def find(path)
      all.find { it.path.to_s == path } or raise ActiveRecord::RecordNotFound
    end

    def directories
      ENV.fetch("GENKAN_SOURCE_DIRS", File.join(Dir.home, "Work")).split(":").compact_blank.map { Pathname(it).expand_path }
    end

    private
      # 同じ運用フォルダで、ジョブだけのサービスも動いていることがあるので、PORT のあるものを優先する
      def main_unit(path, units)
        units.min_by { [ it.port ? 0 : 1, it.name == path.basename.to_s ? 0 : 1, it.name ] }
      end

      # worktree の .git はファイルなので、運用フォルダはここで除かれる
      # フォルダとそのリンクが両方あれば、フォルダを先にする
      def repositories
        directories.select(&:directory?).flat_map(&:children).select do |path|
          path.join(".git").directory? && path.join("bin/rails").file? && path.join("Gemfile.lock").file?
        end.sort_by { [ it.symlink? ? 1 : 0, it.to_s ] }
      end

      # 追加したあとになくなったフォルダは、記録したパスのまま比べる
      def real_path(path)
        path.realpath
      rescue SystemCallError
        path
      end
  end

  def initialize(path, unit: nil)
    @path = path
    @unit = unit
  end

  # すでに運用環境のサービスがある。追加の途中で失敗した作りかけのものは、用意し直すので含めない
  def live?
    unit.present? && !unfinished?
  end

  def service
    unit&.name || path.basename.to_s
  end

  def name
    manifest_name || path.basename.to_s
  end

  def branch
    repository.default_branch
  end

  def procedure
    if unit
      unit.environment["GENKAN_PROCEDURE"] == "standard" ? "standard" : "custom"
    else
      path.join("bin/setup-live").file? ? "custom" : "standard"
    end
  end

  def standard?
    procedure == "standard"
  end

  def port
    unit ? unit.port : (@port ||= Port.next_available if standard?)
  end

  def addable?
    problems.empty?
  end

  # 追加できない理由
  def problems
    @problems ||= if live?
      live_problems
    else
      [ *common_problems, *(standard_problems if standard?) ]
    end
  end

  # 追加はできるが、知らせておくこと
  def warnings
    if !live? && standard? && path.join("config/credentials.yml.enc").file? && !path.join("config/master.key").file?
      [ "config/master.key がありません。credentials の値を使っている場合は、先に置いてください。" ]
    else
      []
    end
  end

  private
    def repository
      @repository ||= Repository.new(path)
    end

    # 用意し直す手順がないもの（自分で作ったサービスなど）は、作りかけとみなさない
    def unfinished?
      App.exists?(service: service, source_path: path.to_s, added_at: nil) && (standard? || path.join("bin/setup-live").file?)
    end

    def live_problems
      [ ("サービスに PORT の設定がありません" unless unit.port) ].compact
    end

    def common_problems
      [
        ("フォルダ名に使えるのは、英小文字・数字・- ・_ だけです" unless path.basename.to_s.match?(NAME_FORMAT)),
        ("同じ名前のサービスがすでにあります" if conflicting_service?),
        ("コミットがありません" unless branch && repository.commit?("refs/heads/#{branch}"))
      ].compact
    end

    # 途中で失敗した追加をやり直すときは、自分の作りかけのサービスがあってもよい
    def conflicting_service?
      Unit.new(service).exists? && !App.exists?(service: service, source_path: path.to_s)
    end

    def standard_problems
      [
        *external_service_problems,
        database_problem,
        ("Node.js のビルドが必要です（package.json）" if path.join("package.json").file?),
        ("割り当てられるポートがありません" unless port)
      ].compact
    end

    def external_service_problems
      gems = path.join("Gemfile.lock").read.scan(/^ {4}(\S+) \(/).flatten
      EXTERNAL_SERVICES.values_at(*gems).compact.uniq.map { "#{it} を使っています" }
    end

    def database_problem
      databases = DatabaseConfiguration.new(path).production

      if databases.blank?
        "config/database.yml の production の設定を読めません"
      elsif databases.any? { it["adapter"] != "sqlite3" }
        "SQLite 以外のデータベースを使っています"
      elsif databases.any? { !it["database"].to_s.start_with?("storage/") }
        "データベースが storage/ の下にありません"
      elsif databases.none? { it["database"] == "storage/production.sqlite3" }
        "本体のデータベースが storage/production.sqlite3 ではありません"
      end
    end

    def manifest_name
      manifest = path.join("app/views/pwa/manifest.json.erb")
      manifest.read[/"name":\s*"([^"<]+)"/, 1] if manifest.file?
    end
end
