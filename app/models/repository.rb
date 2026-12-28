# git のリポジトリか worktree。
class Repository
  Commit = Data.define(:sha, :subject, :committed_at) do
    def short_sha
      sha.first(7)
    end
  end

  FETCH_TIMEOUT = 60
  COMMITS_LIMIT = 100

  attr_reader :path

  def initialize(path)
    @path = Pathname(path)
  end

  # worktree からたどった、元のリポジトリのフォルダ
  def source_path
    common_dir = git("rev-parse", "--path-format=absolute", "--git-common-dir").output
    Pathname(common_dir).dirname if common_dir.end_with?("/.git")
  end

  def default_branch
    @default_branch ||= remote_default_branch || %w[ master main ].find { commit?("refs/heads/#{it}") } || current_branch
  end

  def current_branch
    git("branch", "--show-current").output.presence
  end

  # そのブランチを開いている、ほかの worktree のフォルダ。開いている間は、git がブランチを進めさせない
  def other_worktree_on(branch)
    git("worktree", "list", "--porcelain").output.split("\n\n").map { it.lines(chomp: true) }
      .find { it.include?("branch refs/heads/#{branch}") }&.first&.delete_prefix("worktree ") unless current_branch == branch
  end

  # コミットに、そのファイルが含まれているか
  def file_in?(commit, path)
    git("cat-file", "-e", "#{commit}:#{path}").success?
  end

  # フォルダにあるファイルが、コミットのものと同じか
  def matches?(commit, path)
    git("diff", "--quiet", commit, "--", path).success?
  end

  def commit?(revision)
    git("rev-parse", "--verify", "--quiet", "#{revision}^{commit}").success?
  end

  def head
    commits("-1", "HEAD").first
  end

  def commits_between(from, to)
    commits "--max-count=#{COMMITS_LIMIT}", "#{from}..#{to}"
  end

  def count_between(from, to)
    git("rev-list", "--count", "#{from}..#{to}").output.to_i
  end

  def dirty?
    git("status", "--porcelain", "--untracked-files=no").output.present?
  end

  def remote?
    git("remote").output.lines(chomp: true).include?("origin")
  end

  # 通信が止まると終わらないことがあるので、時間を区切る
  def fetch
    run("timeout", FETCH_TIMEOUT.to_s, "git", "fetch", "--quiet", "origin", env: fetch_env).success?
  end

  private
    # 認証の入力待ちで止まらないようにする。GIT_SSH_COMMAND は core.sshCommand より優先されるので、その設定に付け足す
    def fetch_env
      ssh = git("config", "core.sshCommand").output.presence || "ssh"
      { "GIT_TERMINAL_PROMPT" => "0", "GIT_SSH_COMMAND" => "#{ssh} -o BatchMode=yes -o ConnectTimeout=10" }
    end

    def remote_default_branch
      git("symbolic-ref", "--short", "--quiet", "refs/remotes/origin/HEAD").output.delete_prefix("origin/").presence
    end

    def commits(*arguments)
      git("log", "--no-show-signature", "--format=%H%x09%cI%x09%s", *arguments).output.lines(chomp: true).map do |line|
        sha, committed_at, subject = line.split("\t", 3)
        Commit.new(sha: sha, subject: subject.to_s, committed_at: Time.zone.parse(committed_at))
      end
    end

    def git(*arguments)
      run "git", *arguments
    end

    def run(*command, env: {})
      if path.directory?
        Command.run(*command, chdir: path, env: env)
      else
        Command::Result.new(output: "", error: "#{path} がありません", success: false)
      end
    end
end
