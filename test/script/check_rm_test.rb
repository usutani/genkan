require "test_helper"

# 例は検査に文字列として渡すだけで、実行しない。
class CheckRmTest < ActiveSupport::TestCase
  test "実際にあった失敗を見つける" do
    assert_violation 'if [ "${*: -1}" = off ]; then rm "$ports/$port"; else echo; fi'
    assert_violation "rm -rf $X/home; mkdir -p $X/home"
    assert_violation '$V exec bash -c "rm -f $BD/*-wal $BD/*-shm"; U=$($V exec ls $BD)'
    assert_violation "cat > t/kill.sh <<'E'\nsystemctl --user stop memo; rm -f $DB-wal $DB-shm $DB.*; cp base $DB\nE"
  end

  test "空になりうる書き方を見つける" do
    assert_violation 'rm -r "$HOME/.cache"'
    assert_violation 'rm -r "${dir}/x"'
    assert_violation 'rm -r "${dir?}/x"'
    assert_violation "rm -r ${dir:?}/x"
    assert_violation 'rm -r "${dir:?}/$name"'
    assert_violation 'rm -r "$(command)"'
    assert_violation "rm -r `command`/x"
    assert_violation "rm -f -- \\\n  \"$dir/x\""
    assert_violation "find . -print0 | xargs -0 rm -f $extra"
  end

  test "空なら止まる書き方と、変数のないものは通す" do
    assert_allowed 'rm -f "${repository:?}/config/broken.rb"'
    assert_allowed 'rm "${ports:?}/${port:?}"; echo "$port"'
    assert_allowed 'rm -f -- "${BD:?}/"*-wal && ls $BD'
    assert_allowed 'box bash -c "rm -f -- \"${BD:?}/\"*-wal"; U=$(ls $BD)'
    assert_allowed 'rm -r -- "${files[@]:?}"'
    assert_allowed "rm -r tmp/cache > $log"
    assert_allowed "git rm -q $file; docker run --rm $image; confirm $x; FileUtils.rm_f $x"
    assert_allowed "# rm -r $dir は使わない"
  end

  test "リポジトリに違反がない" do
    output, status = Open3.capture2e(check_rm, chdir: Rails.root.to_s)
    assert status.success?, output
  end

  test "ファイルの違反を、場所と直し方を付けて知らせる" do
    path = work.join("cleanup.sh").tap { it.write "#!/bin/sh\nrm -r $dir/x\n" }
    output, status = Open3.capture2e(check_rm, path.to_s)

    assert_not status.success?
    assert_match "#{path}:2: rm -r $dir/x", output
    assert_match '"${dir:?}/', output
  end

  test "フックは、コマンドとシェルスクリプトの書き込みを止める" do
    assert_equal 2, hook(command: "rm -r $X/home")
    assert_match "command:1: rm -r $X/home", @error
    assert_equal 2, hook(file_path: "/tmp/a.sh", content: "rm -r $X/home")
    assert_equal 2, hook(file_path: "/tmp/new", content: "#!/usr/bin/env bash\nrm -r $X/home")
    assert_equal 2, hook(file_path: "/tmp/a.sh", old_string: "true", new_string: "rm -r $X/home")

    assert_equal 0, hook(command: 'rm -r "${X:?}/home"')
    assert_equal 0, hook(file_path: "/tmp/a.rb", content: "assert_violation 'rm -r $X/home'")
  end

  private
    def assert_violation(text)
      assert_equal 2, hook(command: text), "見逃しました：#{text}"
    end

    def assert_allowed(text)
      assert_equal 0, hook(command: text), "止めてしまいました：#{text}\n#{@error}"
    end

    def hook(**input)
      _, @error, status = Open3.capture3(check_rm, "--hook", stdin_data: { tool_input: input }.to_json)
      status.exitstatus
    end

    def check_rm
      Rails.root.join("bin/check-rm").to_s
    end
end
