---
name: verify-genkan
description: genkan（自作アプリを systemd のユーザーサービスとして追加・更新・起動・停止する Rails アプリ）の Web 画面を、専用の systemd ごとサンドボックスで起動し、本物の Chromium でダミーのアプリを操作して、変更が動くことを証拠付きで確かめる。画面、サービスの起動・停止・再起動、追加・更新の手順（script/）、バックアップ、公開に関わる変更をしたとき、バグを画面で再現したいとき、「動作確認して」「スクリーンショットを撮って」と言われたときに使う。
---

# genkan の動作検証

genkan はこの PC の本物のサービスを操作する。`bin/dev` を直接動かして画面を操作すると、**利用者が毎日使っているアプリが止まる**。検証は必ず `scripts/verify` を通す。リポジトリのルートで次を実行した前提で書く。

```bash
V=.claude/skills/verify-genkan/scripts/verify
$V help
```

必要なもの：Linux（cgroup v2、systemd）、`bwrap`（bubblewrap）、`nsenter`、`mise`、`tailscale`、Chromium、`sqlite3`、Node 22 以上、`bundle check` が通ること。ネットワークには出ない。

## 触ってはいけないもの

運用中のサービス（`genkan`、`coffee-recipes`、`shopping` など）、`~/Work/*-live`、`~/.local/share/`、`~/.config/systemd/user/`、7101 などの運用中のポート、本物の `tailscale serve`。次のことをしない。

- 箱の外で `systemctl --user start / stop / restart`、`systemd-run`、`tailscale serve`、`bin/update-live`、`bin/setup-live`、`script/*` を実行する。
- 箱の外で `bin/dev` や `bin/rails server` を起動して画面を操作する。

`scripts/verify` の「箱」（bwrap のサンドボックス）の中では、これらは見えず、届かない。

| もの | 箱の中 |
|---|---|
| `systemctl`、`systemd-run`、`journalctl` | **本物**。ただし相手は、箱の中だけの `systemd --user` と journald |
| サービス | ダミーと、検証する genkan だけ |
| ホーム（`~/Work`、`~/.config` など） | 空から作った `/home/verify`。mise の Ruby と gem は読み取り専用で見える |
| このリポジトリ | 読み取り専用。`tmp`、`log`、`storage`、`db/schema.rb` は検証用に差し替え |
| ネットワーク、ポート | 箱の中だけの localhost。外から箱の画面は開けない |
| `tailscale` | **代役**（`scripts/box/tailscale`）。公開したことを覚えるだけ |

## Launch

```bash
$V up
```

箱を作り、専用の systemd を起動し、ダミーのアプリを用意し、genkan（`bin/dev`、作業中のコード）とブラウザーを起動して `doctor` まで行う。約 5 秒。`ok` が並び、`evidence:` の行が出て終了コード 0 なら操作できる。途中で失敗したら自動で片付く。

初期状態：

| 名前 | 状態 |
|---|---|
| ダミーのメモ（`dummy-memo`、:3201） | 追加済みで動作中。専用手順のアプリ。版1 で動き、手元の master に版2、origin（箱の中のリポジトリ）に版3 がある。版3 は DB に列を足す |
| 玄関（`genkan`、:7100） | 検証する genkan 自身 |
| ダミーの本棚（`dummy-books`） | まだ追加していない。標準手順で追加できる |
| ダミーのPostgreSQL（`dummy-postgres`） | 追加できない |

ダミーのトップページは、版とメモの一覧を文字だけで返す。

コードの変更は development モードの再読み込みで反映される。`config/`、`Gemfile`、マイグレーションを変えたときは `down` して `up` し直す。

環境は何組でも並べて動かせる（ポートもぶつからない）。独立した手順は、分けて同時に流すと速い。複数あるときは `up` が表示する `run:` の値で選ぶ。

```bash
VERIFY_RUN=20261223105047-372041 $V state
```

## Doctor

```bash
$V doctor
```

読み取りだけの確認。箱が動いていること、**運用環境が中から見えないこと**、サービスがダミーと genkan だけであること、tailscale が代役であること、画面、ブラウザー、起動時と同じコミットかを見る。`FAIL` が出たら操作せず、`down` して `up` し直す。

最後の `host services` は、箱の外の利用者のサービスの PID と起動時刻が `up` の前と同じかを示す。`NOTE` は、その間に利用者がアプリを更新したときにも出る。この道具からは届かないが、理由を確かめて報告する。

## Drive

何を確かめるかは [features/README.md](features/README.md) から選び、その手順に従う。

```bash
$V goto /apps/1
$V click button 停止 --accept
$V expect-text 停止しました
$V expect-text 完了 --within .operation--detail --timeout 60
$V commit dummy-memo broken
$V exec systemctl --user kill -s KILL dummy-memo
$V viewport phone
```

- 要素はロールと名前（完全一致）で指す。分からなければ `$V snapshot` で調べる。
- 結果は `sleep` ではなく `expect`、`expect-text`、`expect-url` で待つ。更新や追加は `--timeout 60` を付ける。
- `exec` は箱の中（`/home/verify`）で動く。`systemctl` などを使うときは必ず `$V exec` を付ける。付け忘れると、本物のサービスに届く。

## Evidence

置き場所は `tmp/verify-genkan/<run>/evidence/`（Git の対象外）。

| 取り方 | ファイル |
|---|---|
| `$V snapshot LABEL` | `LABEL.aria.txt`（URL と画面の内容） |
| `$V screenshot LABEL` | `LABEL.png` |
| `$V state LABEL` | `LABEL.state.txt`（サービスの状態と PID、動いている版、コミット、DB、バックアップ、公開、操作の記録） |
| 自動 | `commands.log`（操作と結果）、`setup.log`、`log/development.log`（リクエスト）。`down` のときに `journal.log`（全サービスのログ）、`tailscale.log`（代役への呼び出し） |

証明の基準：

- ユーザーと同じ経路で、画面から操作する。`exec systemctl` での起動・停止や `rails runner` で状態を作って「動いた」としない。`exec` は、異常終了のような画面から起こせない前提を作るときと、結果を読むときだけ使う。
- 操作の前と後の両方を残す。
- 画面の「完了」だけで済ませず、`state` で実際のサービスを確かめる。再起動したなら PID が変わり、更新したなら動いている版が変わる。
- スクリーンショットは開いて見る。
- 確かめられなかったことは、理由を添えて報告する。

## このスキルでは確かめられないこと

確かめたと報告しない。必要なら、利用者に運用環境での確認を頼む。

- **本物の tailnet への公開**：`tailscale serve` の成否、HTTPS、スマートフォンから開けること、ホスト名の拒否（`config.hosts`）の警告。箱では「開く」のリンクが `http://localhost:<ポート>/` になる。
- **genkan 自身の更新と導入**（`bin/update-live`、`bin/setup-live`）：リポジトリが読み取り専用なので実行できない。`test/script/live_scripts_test.rb` で確かめる。自身の再起動は確かめられる。
- **自作アプリが持つ `bin/update-live`、`bin/setup-live`**：ダミーは持っていない。
- **PC の起動時の自動起動**：`enabled` になったことまでしか分からない。
- **毎日のバックアップなど、本番モードの genkan だけの動作**（Solid Queue）。
- **GitHub との通信、gem のダウンロード**：origin は箱の中のリポジトリ、gem はインストール済みのものを使う。

## Cleanup

```bash
$V down
```

ログを証拠に保存し、`up` が記録した箱の最初のプロセスだけを止める。箱の中のプロセスはすべて一緒に終わる。作業データ（`state/`）を消し、証拠は残す。失敗したときも必ず実行する。`pkill` は使わない。

## Helpers

- `scripts/verify`：上のすべてのコマンド。
- `scripts/box/`：箱の中で `up` が使うもの。`init`（systemd と journald の起動）、`setup`（ダミーの用意）、`seed.rb`（genkan の初期データ）、`tailscale`（代役）。直接は実行しない。
- `scripts/dummy/`：ダミーのアプリのひな型。`Gemfile` は genkan のものを使う。
