# 自作アプリの config/database.yml。ERB を含むので、genkan の環境変数が見えない別のプロセスで評価する。
class Source::DatabaseConfiguration
  SCRIPT = <<~RUBY
    require "erb"; require "json"; require "yaml"
    puts YAML.load(ERB.new(File.read("config/database.yml")).result, aliases: true).fetch(ARGV.first).to_json
  RUBY

  def initialize(path)
    @path = path
  end

  # 設定を、データベースごとの配列で返す。読めなければ nil
  def production
    read "production"
  end

  def development
    read "development"
  end

  private
    def read(environment)
      output, status = Open3.capture2({ "PATH" => "/usr/bin:/bin" }, RbConfig.ruby, "-e", SCRIPT, environment,
        chdir: @path.to_s, err: File::NULL, unsetenv_others: true)

      if status.success?
        configuration = JSON.parse(output)

        # 中身がすべてコメントアウトされていると nil になる
        if configuration.is_a?(Hash)
          configuration.values.all?(Hash) ? configuration.values : [ configuration ]
        end
      end
    rescue JSON::ParserError, SystemCallError
      nil
    end
end
