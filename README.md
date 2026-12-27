# genkan（玄関）

家の Linux PC で普段使いしている自作の Rails アプリを、1か所で追加・管理・起動するアプリ。スマートフォンからも、Tailscale 経由で使えます。

- **玄関**：追加したアプリのアイコンを並べ、押すと開く
- **管理**：稼働状態、起動・停止・再起動、更新、ログ、バックアップ、操作の履歴
- **追加**：`~/Work` にある Rails アプリを選ぶと、本番モードの運用環境を用意する

用意、更新、バックアップ、公開は genkan が行うので、アプリに専用のスクリプトは要りません。`bin/setup-live` や `bin/update-live` を持つアプリではそれを使い、消せば genkan の手順に切り替わります。DB の場所は変わりません。genkan が止まっていても、ほかのアプリは動き続けます。詳しくは [DESIGN.md](DESIGN.md) を見てください。

## 動作環境

[Omarchy](https://omarchy.org/)（Arch Linux）で使っています。Omarchy に固有の機能は使っていないので、次のものが揃うほかの Linux でも動くはずですが、確かめていません。systemd に依存するので、macOS と Windows では動きません。

| 必要なもの | 用途 |
|---|---|
| systemd（ユーザーサービス） | アプリの起動・停止、更新の実行、ログ |
| [mise](https://mise.jdx.dev/) | アプリごとの Ruby |
| [Tailscale](https://tailscale.com/) | スマートフォンなどへの公開 |
| git | 運用環境の用意と更新 |
| sqlite3 コマンド | バックアップとデータのコピー |

- mise は、`.ruby-version` を読む設定にする：`mise settings add idiomatic_version_file_enable_tools ruby`
- Tailscale は、管理コンソールで Serve と HTTPS Certificates を有効にする

> [!IMPORTANT]
> genkan にログインはありません。開ける端末は、この PC のアプリを操作できます。tailnet の中だけで使い、ほかの人の端末を tailnet に入れるときは、先に ACL でこの PC へのアクセスを制限してください。

## 導入

自分のユーザーで `tailscale serve` を使えるようにします。PC ごとに一度だけ行います。まだだと公開に失敗し、`bin/setup-live` が途中で止まります。

```bash
sudo tailscale set --operator=$USER
```

```bash
git clone https://github.com/usutani/genkan.git ~/Work/genkan
```

```bash
cd ~/Work/genkan && mise install && mise exec -- bundle install && mise exec -- bin/setup-live
```

`~/Work/genkan-live` に運用環境ができ、`https://<マシン名>.<tailnet>.ts.net:47101/` で開けます。ログインしなくても PC の起動時に動かすには、最後に表示される `loginctl enable-linger` を一度だけ行います。

URL は最後に表示されます。あとから確かめるときは、次のコマンドを使います。開けない状態なら、その理由を表示します。

```bash
cd ~/Work/genkan && mise exec -- bin/rails genkan:url
```

そのあと、画面の「管理」→「追加」から、genkan 自身とほかのアプリを追加します。すでに運用環境が動いているアプリは、サービスに触れずにそのまま載ります。

## 設定

アプリを探す場所は、既定では `~/Work` です。変えるには `~/.config/genkan/env` に絶対パスを `:` 区切りで書き、genkan を再起動します。

```
GENKAN_SOURCE_DIRS=/home/<ユーザー>/Work:/home/<ユーザー>/Projects
```

開発環境と運用環境で使うポートの一覧は、[DESIGN.md の「7. 技術と運用」](DESIGN.md#7-技術と運用)にあります。

## tailnet への公開

標準手順で追加したアプリは genkan が公開します。`bin/setup-live` を持つアプリは、初めはアプリ自身の公開に任せますが、詳細の「設定」→「genkan で公開する」で genkan に切り替えられます。アプリから公開の処理を外すときは、次の順に進めます。

1. 「genkan で公開する」を押す（再起動はしません）。
2. `bin/setup-live` が作るサービスの起動コマンドから公開の処理（`--tailscale` など）を外し、`bin/setup-live` を実行し直す。
3. 玄関から開けることを確かめる。

## 更新

画面の「更新」で、GitHub の変更を手元の既定ブランチに入れ（早送りできるときだけ）、運用環境に反映します。genkan 自身も同じです。画面が開けないときは、ターミナルで行います。

```bash
cd ~/Work/genkan && git pull --ff-only && mise exec -- bin/update-live
```

## データとバックアップ

| もの | 場所 |
|---|---|
| genkan の DB と操作の出力 | `~/.local/share/genkan/` |
| 各アプリのバックアップ | DB と同じ、または `~/.local/share/<名前>/` の `backups/` |
| genkan が作った秘密情報 | `~/.config/genkan/secrets/` |

標準手順で追加したアプリの DB は `<名前>-live/storage/` にあります。**`<名前>-live` フォルダを消すとデータも消えます。** Active Storage の添付ファイルはバックアップに含まれません。

追加したアプリの DB は、genkan が毎日 12:00 にバックアップし、30日分を残します。その時刻に PC か genkan が動いていない日は作られません。

アプリの詳細の「バックアップ」で「戻す」を押すと、運用データをその内容に戻せます。今のデータは「復元前」のバックアップに最新10件まで残り、それを選べば取り消せます。古いバックアップには、今のコードのマイグレーションを適用します。戻すのは本体の DB だけです。

genkan 自身は PC で戻します。画面から戻せないときも同じです。サービスを止め、`-wal` が残っていないことを確かめてから、バックアップを DB の場所にコピーして起動します。

```bash
systemctl --user stop <名前>
```

```bash
sqlite3 <DB> "PRAGMA wal_checkpoint(TRUNCATE)" && ls <DB>-wal
```

`ls` が「ファイルがない」と答えれば、コピーできます。`-wal` が残っていれば、ほかで DB を開いています。消さずに、開いているものを閉じてください。

```bash
cp <DB> <DB>.before-restore && cp <バックアップ> <DB>
```

```bash
systemctl --user start <名前>
```

この手順では、マイグレーションは適用されません。古いバックアップに戻したときは、続けて更新し、DB を今のコードに合わせます。genkan 自身は次のコマンドで、ほかのアプリは画面の「更新」で行います。

```bash
cd ~/Work/genkan && mise exec -- bin/update-live
```

### 運用データで開発する

アプリの詳細の「運用データを開発環境にコピー」で、今のデータかバックアップを選び、開発 DB を置き換えます。先に開発サーバーを止めてください。元の開発 DB は、同じフォルダの `development-before-pull-*.sqlite3` に5件まで残ります。

## アプリを削除する

「設定」の「一覧から外す」は、genkan の表示から外すだけです。サービスもデータも残り、アプリは動き続けます。サービスや運用環境も消すときは、ターミナルで行います。

1. 必要なら、アプリの詳細の「バックアップ」でバックアップを作る。
2. サービスを止める。genkan が公開しているものは、公開も解除される。

   ```bash
   systemctl --user disable --now <名前>
   ```

3. 「設定」の「一覧から外す」を押す。
4. サービスの設定を消す。

   ```bash
   rm ~/.config/systemd/user/<名前>.service
   ```

   「genkan で公開する」を使っていたアプリでは、その設定も消す。

   ```bash
   rm ~/.config/systemd/user/<名前>.service.d/genkan.conf && rmdir ~/.config/systemd/user/<名前>.service.d
   ```

   ```bash
   systemctl --user daemon-reload
   ```

5. 運用フォルダも消すなら、開発フォルダで行う。

   ```bash
   git worktree remove ../<名前>-live
   ```

> [!WARNING]
> 標準手順で追加したアプリでは、運用フォルダを消すと、中の `storage/` にある DB と添付ファイルも、確認なしに消えます。添付ファイルはバックアップに含まれないので、必要なら先に `storage/` を別の場所にコピーしてください。

バックアップ、`~/.config/genkan/secrets/<名前>.env`、開発フォルダは残ります。`bin/setup-live` を持つアプリの DB は、サービスの `DATABASE_PATH` の場所に残ります（設定がなければ、運用フォルダの中にあり、一緒に消えます）。

## 開発

```bash
bin/setup --skip-server && bin/dev
```

http://localhost:7100/ で開きます。開発中の画面からも、この PC の実際のサービスを操作できるので注意してください。

```bash
bin/ci
```

## ライセンス

[MIT](LICENSE)
