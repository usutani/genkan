# 更新

反映していないコミットを確かめてから、運用環境を最新にする。更新の前に DB をバックアップし、失敗したら元の版で動き続ける。

## Sub-features

- `upgrade-list` 手元のコミットと、GitHub にだけあるコミット（「GitHub」の印）が並ぶ。
- `upgrade-run` 取り込み、バックアップ、マイグレーション、再起動まで進み、「完了」になる。
- `upgrade-latest` 反映するものがなければ「運用環境は最新です」と出る。
- `upgrade-seed` 設定すると、更新のたびにシードが入る。
- `upgrade-diverged` 手元と GitHub が分かれていると理由が出て、手元のコミットだけで更新できる。
- `upgrade-broken` ビルドに失敗すると元の版に戻り、管理の画面に警告が出る。

## How to get to it (user POV)

- アプリの詳細の「更新」を押す。

## Driving it with verify

Preconditions:

- `$V up` した直後。「成功」と「失敗」は環境を分ける。

成功：

- **シードを有効にする。** `$V goto /apps/1/edit`、`$V click checkbox 更新のたびにシードを投入する`、`$V click button 保存`。
- **確かめる。** `$V state upgrade-before`、`$V click link 更新`、`$V snapshot upgrade-list`。版3（GitHub の印）と版2 が並び、「シードも投入します。」と出る。
- **更新する。** `$V click button 更新する`、`$V expect-text 完了 --within .operation--detail --timeout 60`、`$V screenshot upgrade-run`。`$V state upgrade-after` で、応答が版3、`dummy-memo` と `dummy-memo-live` が同じコミット、`dummy-memo live` に列 `done`、「運用のメモ」が残り、「シードのメモ 版3」が増え、`production-*.sqlite3` が 1 つ。
- **最新。** `$V goto /apps/1/upgrade/new`、`$V expect-text 運用環境は最新です`。

失敗：

- **壊れた版を作る。** `$V commit dummy-memo broken`、`$V goto /apps/1/upgrade/new`、`$V snapshot upgrade-diverged`。「手元の master と GitHub の両方に、相手にないコミットがあります。」と出る。
- **更新する。** `$V click button 手元のコミットだけで更新する`、`$V expect-text 失敗 --within .operation--detail --timeout 60`、`$V expect-text "Going back to the previous commit"`、`$V screenshot upgrade-broken`。
- **元の版で動いている。** `$V goto /apps/1`、`$V expect-text 動作中 --timeout 30`。`$V state upgrade-broken-after` で、応答が版1、`dummy-memo-live` が版1 のまま、DB に列 `done` がない。`$V goto /apps`、`$V expect-text 前回の更新は失敗しました`。

## Gotchas

- 版3 は origin にだけある。`commit` で手元に足すと必ず分かれるので、`upgrade-broken` と `upgrade-diverged` は同じ流れで確かめる。
- 失敗のあともサービスを起動し直すので、PID は変わる。
- 確かめているのは genkan の手順での更新。`bin/update-live` を持つアプリと genkan 自身の更新は、確かめられない。
