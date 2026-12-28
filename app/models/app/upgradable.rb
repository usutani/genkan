module App::Upgradable
  extend ActiveSupport::Concern

  OWN_SCRIPT = "bin/update-live"

  class_methods do
    def fetch_all
      added.each(&:fetch)
    end
  end

  # GitHub の状態を確かめる。origin がなければ何もしない。確かめられなければ false
  def fetch
    !source.remote? || source.fetch
  end

  # bin/update-live には、サービスの環境変数を渡さない。DB の場所などはアプリの側で決める
  def upgrade
    raise Command::Failed, upgrade_blocker if upgrade_blocker

    pull = [ "--pull", remote_branch_sha ] if pullable?
    operations.launch "upgrade", "script/upgrade", source_path, branch, *pull, "--", *upgrade_command,
      environment_of: (unit unless own_upgrade_script?)
  end

  # 更新できない理由
  def upgrade_blocker
    if branch.nil? || !source.commit?(branch_ref)
      "開発フォルダか、その既定ブランチが見つかりません：#{source_path}"
    elsif own_upgrade_script?
      "開発フォルダの #{OWN_SCRIPT} が、反映するコミットのものと違います。#{branch} に切り替えるか、変更をコミットしてください" unless own_upgrade_script_ready?
    elsif !unit.live?
      "運用環境のサービスかフォルダが見つかりません：#{service}"
    elsif port.nil?
      "サービスに PORT の設定がありません"
    end
  end

  # 自作アプリに bin/update-live があればそれを使い、なければ genkan の手順で更新する。
  # 更新で消えることもあるので、反映するコミットで調べる
  def own_upgrade_script?
    custom? && source.file_in?(target, OWN_SCRIPT)
  end

  # genkan からの最後の更新が失敗していれば、その操作
  def failed_upgrade
    operations.latest_first.find_by(kind: "upgrade")&.then { it if it.failed? }
  end

  # 運用環境にまだないコミット。手元の既定ブランチにあるもの
  def pending_commits
    @pending_commits ||= source.commits_between(live_sha, branch_ref)
  end

  # GitHub にだけあるコミット
  def incoming_commits
    @incoming_commits ||= tracked? ? source.commits_between(branch_ref, remote_ref) : []
  end

  def pending_count
    if live_sha
      source.count_between(live_sha, branch_ref) + (tracked? ? source.count_between(branch_ref, remote_ref) : 0)
    else
      0
    end
  end

  def pullable?
    incoming_commits.any? && pull_blocker.nil?
  end

  # GitHub のコミットを手元の既定ブランチに入れられない理由
  def pull_blocker
    if incoming_commits.any?
      if source.count_between(remote_ref, branch_ref).positive?
        "手元の #{branch} と GitHub の両方に、相手にないコミットがあります。"
      elsif source.current_branch == branch && source.dirty?
        "開発フォルダに、コミットしていない変更があります。"
      elsif worktree = source.other_worktree_on(branch)
        "手元の #{branch} を、別の worktree（#{worktree}）で開いています。"
      end
    end
  end

  def branch
    source.default_branch
  end

  def live_commit
    @live_commit ||= live.head
  end

  private
    def live_sha
      live_commit&.sha
    end

    # 運用環境に反映するコミット
    def target
      pullable? ? remote_branch_sha : branch_ref
    end

    def branch_ref
      "refs/heads/#{branch}"
    end

    def remote_ref
      "refs/remotes/origin/#{branch}"
    end

    def tracked?
      source.commit?(remote_ref)
    end

    # 画面で確かめたコミットまでを反映するため、ブランチ名ではなくコミットで渡す
    def remote_branch_sha
      incoming_commits.first.sha
    end

    def upgrade_command
      if own_upgrade_script?
        [ Command.find!("mise"), "exec", "--", OWN_SCRIPT ]
      else
        [ RbConfig.ruby, Rails.root.join("script/update-standard"),
          branch, live_path, service, port, database_path, backup_directory, Command.find!("mise"), *("--seed" if seed_on_upgrade?) ]
      end
    end

    # 実行するのは、開発フォルダで開いているファイル。既定ブランチを開いていれば、GitHub のコミットを取り込むと新しくなる
    def own_upgrade_script_ready?
      (pullable? && source.current_branch == branch) || source.matches?(target, OWN_SCRIPT)
    end
end
