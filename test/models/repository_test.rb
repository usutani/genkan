require "test_helper"

class RepositoryTest < ActiveSupport::TestCase
  test "worktree から元のリポジトリをたどる" do
    source = create_live_source

    assert_equal source, Repository.new(work.join("notes-live")).source_path
  end

  test "origin の既定ブランチを使う" do
    source = create_live_source
    git source, "switch", "-qc", "topic"

    assert_equal "master", Repository.new(source).default_branch
    assert_equal "topic", Repository.new(source).current_branch
  end

  test "リモートがなくても既定ブランチが分かる" do
    source = create_source

    assert_equal "master", Repository.new(source).default_branch
    assert_not Repository.new(source).remote?
  end

  test "コミットの内容を読む" do
    source = create_source
    sha = commit(source, "タブ\tを含む件名")

    head = Repository.new(source).head
    assert_equal sha, head.sha
    assert_equal "タブ\tを含む件名", head.subject
  end

  test "git log に署名の確認結果を出す設定でも、コミットの内容を読む" do
    source = create_source
    sha = commit(source, "変更")
    work.join("gpg").write "#!/bin/sh\necho 'gpg: Signature made' >&2\n"
    work.join("gpg").chmod 0o755
    git source, "config", "gpg.program", work.join("gpg").to_s
    git source, "config", "log.showSignature", "true"
    signed = sign(source, sha)

    head = Repository.new(source).head
    assert_equal signed, head.sha
    assert_equal "変更", head.subject
  end

  test "GitHub の変更を取り込む" do
    source = create_live_source
    sha = commit(work.join("upstream"), "クラウドの変更")

    assert Repository.new(source).fetch
    assert_equal sha, git(source, "rev-parse", "origin/master")
  end

  test "通信が止まったら、fetch を打ち切る" do
    server = TCPServer.new("127.0.0.1", 0)
    source = create_live_source
    git source, "remote", "set-url", "origin", "git://127.0.0.1:#{server.addr[1]}/notes"

    stub_const Repository, :FETCH_TIMEOUT, 1 do
      Timeout.timeout(10) { assert_not Repository.new(source).fetch }
    end
  ensure
    server&.close
  end

  test "リポジトリに設定した ssh のコマンドで、入力待ちをせずに fetch する" do
    source = create_live_source
    work.join("ssh").write "#!/bin/sh\necho \"$*\" >> #{work.join("ssh.log")}\nexit 1\n"
    work.join("ssh").chmod 0o755
    git source, "remote", "set-url", "origin", "git@github.example:me/notes.git"
    git source, "config", "core.sshCommand", "#{work.join("ssh")} -i key"

    assert_not Repository.new(source).fetch
    assert_match(/^-i key -o BatchMode=yes .*git-upload-pack/, work.join("ssh.log").read)
  end

  test "フォルダがなくなっていても落ちない" do
    repository = Repository.new("/no/such/directory")

    assert_nil repository.head
    assert_nil repository.default_branch
    assert_not repository.dirty?
  end

  private
    # 鍵を使わずに、署名の付いたコミットに置き換える
    def sign(source, sha)
      headers, message = git(source, "cat-file", "commit", sha).split("\n\n", 2)
      signature = "gpgsig -----BEGIN PGP SIGNATURE-----\n \n dummy\n -----END PGP SIGNATURE-----"
      work.join("signed").write "#{headers}\n#{signature}\n\n#{message}\n"
      git(source, "hash-object", "-t", "commit", "-w", work.join("signed").to_s).tap { git source, "reset", "-q", "--hard", it }
    end
end
