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

  test "フォルダがなくなっていても落ちない" do
    repository = Repository.new("/no/such/directory")

    assert_nil repository.head
    assert_nil repository.default_branch
    assert_not repository.dirty?
  end
end
