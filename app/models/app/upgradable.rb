module App::Upgradable
  extend ActiveSupport::Concern

  class_methods do
    def fetch_all
      added.each(&:fetch)
    end
  end

  # GitHub の状態を確かめる。origin がなければ何もしない。確かめられなければ false
  def fetch
    !source.remote? || source.fetch
  end

  def upgrade
    pull = [ "--pull", remote_branch_sha ] if pullable?
    operations.launch "upgrade", "script/upgrade", source_path, branch, *pull, "--", *upgrade_command
  end

  # 自作アプリに bin/update-live があればそれを使い、なければ genkan の手順で更新する。
  # 更新で消えることもあるので、反映するコミットで調べる
  def own_upgrade_script?
    custom? && source.file_in?(pullable? ? remote_branch_sha : branch_ref, "bin/update-live")
  end

  # genkan からの最後の更新が失敗していれば、その操作
  def failed_upgrade
    operations.latest_first.find_by(kind: "upgrade")&.then { it if it.failed? }
  end

  # 普段使い用にまだないコミット。手元の既定ブランチにあるもの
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
        "開発用フォルダに、コミットしていない変更があります。"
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
        [ Command.find("mise"), "exec", "--", "bin/update-live" ]
      else
        [ *database_environment, RbConfig.ruby, Rails.root.join("script/update-standard"),
          branch, live_path, service, port, database_path, backup_directory, Command.find("mise"), *("--seed" if seed_on_upgrade?) ]
      end
    end

    # サービスが DATABASE_PATH で DB の場所を決めていれば、マイグレーションにも同じものを渡す
    def database_environment
      [ "env", "DATABASE_PATH=#{database_path}" ] if unit.environment["DATABASE_PATH"]
    end
end
