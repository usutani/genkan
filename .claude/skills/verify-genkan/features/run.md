# 起動・停止・再起動

アプリの詳細から、サービスを止め、起動し、再起動できる。状態は玄関と管理の画面にも出る。genkan 自身は再起動だけできる。

## Sub-features

- `run-stop-cancel` 確認ダイアログでキャンセルすると止まらない。
- `run-stop` 止めると「停止中」になり、応答しなくなる。
- `run-start` 起動すると「動作中」に戻る。
- `run-restart` 再起動すると、別のプロセスで動く。
- `run-crash` 異常終了すると自動で起動し直し、その間は「異常終了」と出る。待っている間も停止できる。
- `run-log` ログが読める。
- `run-own` genkan 自身は停止できず、再起動は最後まで進んで「完了」になる。

## How to get to it (user POV)

- 「管理」からアプリを選ぶ。停止中のアプリは、玄関から選んでも同じ画面が開く。

## Driving it with verify

Preconditions:

- `$V up` した直後。

- **停止をやめる。** `$V state run-stop-before`、`$V goto /apps/1`、`$V click button 停止 --dismiss`、`$V expect button 停止`。
- **停止する。** `$V click button 停止 --accept`、`$V expect-text 停止しました`、`$V expect button 起動`。`$V state run-stop-after` で `dummy-memo.service inactive pid=0`、`no answer`。
- **玄関から起動する。** `$V goto /`、`$V expect-text 停止中`、`$V click link "ダミーのメモ 停止中"`、`$V click button 起動`、`$V expect-text 動作中 --timeout 20`。`$V state run-start` で `active`、版1 の応答。
- **再起動する。** `$V click button 再起動`、`$V expect-text 再起動しました`、`$V expect-text 動作中 --timeout 20`。`$V state run-restart` の PID が `run-start` と違う。
- **ログ。** `$V click link ログ`、`$V expect-text "Listening on"`。
- **異常終了。** `$V exec systemctl --user kill -s KILL dummy-memo`、`$V goto /apps/1`、`$V snapshot run-crash` に「異常終了」と「停止」のボタン、`$V expect-text 動作中 --timeout 30`（画面は自動で読み直される）。`$V state run-crash-after` の PID が変わっている。
- **genkan 自身。** `$V goto /apps/2`、`$V expect button 停止 --absent`、`$V click button 再起動`、`$V expect-text 完了 --within .operation--detail --timeout 40`。`$V state run-own` で `genkan.service` の PID が変わり、操作の記録が `genkan | restart | completed`。
- **証拠。** `$V goto /apps`、`$V screenshot run`。

## Gotchas

- ダミーは異常終了の 10 秒後に起動し直す。それまで「異常終了」が続くのは正しい。起動するたびに落ちるものは、起動した直後だけ「起動中」と出る。
- 画面が「動作中」になる前に `state` を取ると、サービスは `active` でも `no answer` になる。先に `expect-text 動作中` で待つ。
- 停止・起動を `exec systemctl` で行っても、画面の機能を確かめたことにはならない。
