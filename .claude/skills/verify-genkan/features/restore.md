# バックアップの内容に戻す

選んだバックアップの内容に、運用データを戻せる。今のデータは「復元前」のバックアップに残り、それを選べば取り消せる。失敗したら元のデータのまま動く。

## Sub-features

- `restore-old` 列を足す前のバックアップに戻すと、マイグレーションが適用されて動く。
- `restore-undo` 「復元前」を選んで取り消せる。
- `restore-stopped` 停止中のアプリは、戻しても停止したまま。
- `restore-newer` 運用中のコードと合わないバックアップは、理由を示して戻さない。
- `restore-fail` 戻したデータで起動できなければ、元のデータで動く。
- `restore-in-use` ほかで DB を開いていれば、差し替えない。
- `restore-own` genkan 自身には「戻す」が出ない。
- `restore-phone` スマートフォンの幅で崩れない。

## How to get to it (user POV)

- アプリの詳細の「バックアップ」で、一覧の「戻す」。

## Driving it with verify

Preconditions:

- `$V up` した直後。次を設定する。`D=/home/verify/.local/share/dummy-memo`、`W="--within .operation--detail --timeout 90"`。
- `<手動>` は `$V exec ls $D/backups` で調べた `manual-…` の名前。
- `restore-stopped` 以降は、先に `$V goto /apps/1/backups`、`$V click button 今すぐバックアップ`、`$V expect-text バックアップしました` を行い、`$V exec sqlite3 $D/production.sqlite3 "INSERT INTO memos(body) VALUES('あとのメモ')"` で今のデータと区別できるようにする。

- **戻す。** 手動でバックアップし、`$V goto /apps/1/upgrade/new`、`$V click button 更新する`、`$V expect-text 完了 $W`。「あとのメモ」を足し、`$V state restore-old-before` と `$V exec sha256sum $D/backups/<手動>`。`$V goto /apps/1/backups`、`$V click link "<手動> の内容に戻す"`、`$V expect-text 1件を適用`、`$V screenshot restore-old-confirm`、`$V click button この内容に戻す`、`$V expect-text 完了 $W`、`$V state restore-old-after`。「あとのメモ」が消え、版3 のまま PID が変わり、ハッシュは同じ。
- **取り消す。** 続けて `$V goto /apps/1/backups`、`before-restore-…` の「戻す」から同じように戻す。`$V state restore-undo-after` に「あとのメモ」がある。
- **停止中。** `$V goto /apps/1`、`$V click button 停止 --accept`、`$V expect-text 停止しました`。`<手動>` に戻す。`$V state restore-stopped-after` で `inactive` のまま、「あとのメモ」がない。
- **合わないバックアップ。** `$V exec sqlite3 $D/backups/<手動> "VACUUM INTO '$D/backups/manual-20300101-000000.sqlite3'"`、`$V exec sqlite3 $D/backups/manual-20300101-000000.sqlite3 "INSERT INTO schema_migrations VALUES('20300101000000')"`。その「戻す」を押し、`$V expect-text 戻せません`、`$V snapshot restore-newer` でボタンが `disabled`。
- **失敗。** 同じように `manual-20300102-000000.sqlite3` を作り、`毒` というメモを足す。`$V exec bash -c 'cd ~/Work/dummy-memo-live && sed -i "1i raise %q(bad data) if IO.popen([%q(sqlite3), ENV[%q(DATABASE_PATH)], %q(SELECT body FROM memos)], &:read).include?(%q(毒))" config.ru'` で、そのデータのときだけ起動に失敗させる。戻して `$V expect-text 失敗 $W`。`$V state restore-fail-after` に「あとのメモ」があり、「毒」はなく、版1 で応答する。
- **使用中。** `$V exec systemd-run --user --quiet --unit=dummy-holder sqlite3 $D/production.sqlite3 "SELECT 1 FROM memos" ".system sleep 60"` で DB を開いたままにして `<手動>` に戻す。`$V expect-text 失敗 $W`、`$V expect-text "another process is using"`。`$V state restore-in-use-after` に「あとのメモ」があり、応答する。
- **genkan 自身。** 箱の genkan には運用 DB がないので、`$V exec bash -c "mkdir -p '$PWD/storage/backups' && sqlite3 $D/production.sqlite3 \"VACUUM INTO '$PWD/storage/backups/manual-20260101-000000.sqlite3'\""` でファイルを置く（箱の中だけの `storage`）。`$V goto /apps/2/backups`、`$V expect-text manual-20260101-000000.sqlite3`、`$V expect-text 復元は PC で行います`、`$V snapshot restore-own` に「戻す」がない。`$V goto "/apps/2/restoration/new?backup=manual-20260101-000000.sqlite3"` でも、`$V expect-text 戻せません`。
- **スマートフォン。** `$V viewport phone` で、一覧と確認画面を `$V screenshot`。

## Gotchas

- 失敗の手順は、`/up` を待つので約60秒かかる。
- 失敗の直後は起動の途中で、`state` の版が空のことがある。`$V goto /apps/1` で「動作中」になるのを待つ。
- 別の DB（Solid Queue）を持つアプリと、途中の段階での強制終了は、ダミーでは確かめられない。`test/script/live_scripts_test.rb` を見る。
- 添付ファイルと、大きな DB は確かめていない。
