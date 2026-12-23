# 外部のコマンドを、シェルを通さずに実行する。
class Command
  Result = Data.define(:output, :error, :success) do
    alias_method :success?, :success
  end

  Failed = Class.new(StandardError)

  class << self
    def run(*arguments, chdir: Dir.home, env: {})
      output, error, status = Open3.capture3(env, *arguments, chdir: chdir.to_s)
      Result.new(output: output.scrub.strip, error: error.scrub.strip, success: status.success?)
    rescue SystemCallError => error
      Result.new(output: "", error: error.message, success: false)
    end

    def run!(*arguments, **options)
      run(*arguments, **options).tap do |result|
        raise Failed, result.error.presence || "#{arguments.first} が失敗しました" unless result.success?
      end
    end

    # ~/.local/bin はユーザーサービスの PATH に入っていないことがあるので、あわせて探す
    def find(name)
      search_path.map { File.join(it, name) }.find { File.executable?(it) && File.file?(it) }
    end

    def find!(name)
      find(name) || raise(Failed, "#{name} が見つかりません")
    end

    def search_path
      ENV["PATH"].split(File::PATH_SEPARATOR) | [ File.join(Dir.home, ".local/bin"), "/usr/local/bin", "/usr/bin", "/bin" ]
    end
  end
end
