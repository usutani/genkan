# 自作アプリの config/database.yml。ERB を含むので、genkan の環境変数が見えない別のプロセスで評価する。
class Source::DatabaseConfiguration
  SCRIPT = <<~RUBY
    require "erb"; require "json"; require "yaml"
    puts YAML.load(ERB.new(File.read("config/database.yml")).result, aliases: true).fetch("production").to_json
  RUBY

  def initialize(path)
    @path = path
  end

  # 本番の設定を、データベースごとの配列で返す。読めなければ nil
  def production
    output, status = Open3.capture2({ "PATH" => "/usr/bin:/bin" }, RbConfig.ruby, "-e", SCRIPT,
      chdir: @path.to_s, err: File::NULL, unsetenv_others: true)

    if status.success?
      configuration = JSON.parse(output)
      configuration.values.all?(Hash) ? configuration.values : [ configuration ]
    end
  rescue JSON::ParserError, SystemCallError
    nil
  end
end
