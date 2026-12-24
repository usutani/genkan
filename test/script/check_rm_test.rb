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

  test "リダイレクトの後ろも調べる" do
    assert_violation "rm -rf 2>/dev/null $X/home"
    assert_violation "rm -rf &>/dev/null $X/home"
    assert_violation "rm -rf 2>&1 $X/home"
    assert_violation 'rm -rf "${dir:?}/${name:?}" > "$log" "$x"'
    assert_violation "rm -rf >$(date +%F).log $X/home"

    assert_allowed 'rm -rf "${dir:?}/x" 2>> "$log dir/a" >&2'
    assert_allowed 'bash -c "rm -r tmp/cache > $log"; echo "$y"'
  end

  test "引用符の中の記号を、コマンドの区切りとみなさない" do
    assert_violation 'rm -rf "a (b)/$x"'
    assert_violation 'rm -rf "a;b/$x"'
    assert_violation "rm -rf 'a;b' $x"
    assert_violation "rm -rf !(a|b)/$x"
    assert_violation 'rm -rf a\;b/$x'
    assert_violation 'bash -c "rm -rf \"a;b/$x\""'
    assert_violation 'bash -c "rm -rf \$x/home"'
    assert_violation %q(bash -c 'rm -r '"$x/a")
    assert_violation 'y="$(rm -rf "$x/home")"'
    assert_violation %(echo "a\nb"; rm -rf "$x/home")

    assert_allowed 'rm -rf "a (b)/${x:?}"; echo "$y"'
    assert_allowed 'bash -c "rm -rf a"; echo "$y"'
    assert_allowed "bash -c 'rm -rf a'; echo '$y'"
    assert_allowed %q(ssh host 'bash -c "rm -r a"'; echo "$y")
    assert_allowed 'find . -name a -exec rm {} \; -o -name $y'
  end

  test "パスの途中のコマンド置換を見つけ、閉じる記号は通す" do
    assert_violation "rm -rf /tmp/`cat x`"
    assert_violation 'rm -rf "/tmp/`cat x`"'
    assert_violation "x=`date`; rm -rf /tmp/`cat x`"

    assert_allowed "x=`rm -rf a`; echo $x"
    assert_allowed "`rm -rf a`と`$x`"
  end

  test "文章の中のコードは、閉じるバッククォートの後ろに記号が続いても通す" do
    assert_allowed "Run `rm -rf tmp`, then restart `$x`."
    assert_allowed "Run `rm -rf tmp`. Then `$x`"
    assert_allowed "**`rm -rf tmp`**: `$x`"
    assert_allowed "[`rm -rf tmp`](https://example.com/$x)"
    assert_allowed 'git commit -m "Run `rm -rf tmp`, then `$x`"'

    assert_violation "Run `rm -rf $x/tmp`, then restart."
    assert_violation "x=`date\n`; rm -rf /tmp/`cat x`"
    assert_violation "x=`date\n`; rm -rf /tmp/`./name`"
  end

  test "空の要素があると別のパスになる、配列の連結を見つける" do
    assert_violation 'rm -r "${d[@]:?}/x"'
    assert_violation 'rm -r "/home/${d[@]:?}"'
    assert_violation 'rm -r "${d[@]:?}"/x'
    assert_violation 'rm -r /home/"${d[@]:?}"'

    assert_allowed 'rm -r -- "${d[@]:?}"; ls'
    assert_allowed 'bash -c "rm -r -- \"${d[@]:?}\""'
    assert_allowed 'rm -r "${d[0]:?}/x"'
  end

  test "シェルの rm ではないサブコマンドは通し、コンテナの中の rm は調べる" do
    assert_allowed "git -C /x rm $f"
    assert_allowed 'git -C "$dir" --no-pager rm -r $f'
    assert_allowed "docker compose rm $svc"
    assert_allowed "docker compose -f a.yml rm $svc"
    assert_allowed "docker container rm $svc"

    assert_violation "docker exec app rm -rf $X/home"
    assert_violation "docker run --rm image rm -rf $X/home"
    assert_violation "git -C /x; rm -rf $X/home"
    assert_violation "git ls-files | xargs rm -rf $X/home"
  end

  test "Edit は、置き換えた後のファイルを調べる" do
    path = work.join("cleanup.sh").tap { it.write "#!/bin/sh\nrm -r \"${dir:?}/x\"\nrm -r $old/x\n" }.to_s

    assert_equal 2, hook(file_path: path, old_string: "${dir:?}", new_string: "$dir")
    assert_match "#{path}:2:", @error
    assert_no_match "$old", @error
    assert_equal 0, hook(file_path: path, old_string: "/bin/sh", new_string: "/bin/bash")
    assert_equal 0, hook(file_path: path, old_string: "$old/x", new_string: '"${old:?}/x"')
  end

  test "Edit で、前からある違反と同じ文を増やすのを止める" do
    path = work.join("cleanup.sh").tap { it.write "#!/bin/sh\nrm -r $old/x\ntrue\n" }.to_s

    assert_equal 2, hook(file_path: path, old_string: "true", new_string: "rm -r $old/x")
    assert_equal 0, hook(file_path: path, old_string: "rm -r $old/x\ntrue", new_string: "true\nrm -r $old/x")
  end

  test "Edit の replace_all は、すべて置き換えて調べる" do
    path = work.join("cleanup.sh").tap { it.write "echo DIR\nrm -r DIR/x\n" }.to_s

    assert_equal 0, hook(file_path: path, old_string: "DIR", new_string: "$dir")
    assert_equal 2, hook(file_path: path, old_string: "DIR", new_string: "$dir", replace_all: true)
  end

  test "文字コードの設定によらず止め、調べられない入力も止める" do
    input = { tool_input: { command: "echo 日本語; rm -rf $X/home" } }.to_json
    _, error, status = Open3.capture3({ "LC_ALL" => "C" }, check_rm, "--hook", stdin_data: input)
    assert_equal 2, status.exitstatus
    assert_match "command:1:", error.dup.force_encoding("UTF-8")

    _, _, status = Open3.capture3(check_rm, "--hook", stdin_data: "{")
    assert_equal 2, status.exitstatus
  end

  test "シェルを実行するツールと、ファイルを書くツールをフックの対象にする" do
    hooks = JSON.parse(Rails.root.join(".claude/settings.json").read).dig("hooks", "PreToolUse")
    matcher = hooks.find { it["hooks"].any? { |hook| hook["command"].include?("check-rm") } }["matcher"]
    assert_equal %w[ Bash Edit Monitor Write ], matcher.split("|").sort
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
