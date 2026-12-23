# バックアップと運用データのコピー

運用中の DB を手動でバックアップでき、今のデータかバックアップで開発 DB を置き換えられる。運用データは変わらない。

## Sub-features

- `data-backup` 「今すぐバックアップ」で、手動のバックアップが一覧に増える。
- `data-pull` 今のデータを開発 DB にコピーする。
- `data-pull-again` もう一度コピーすると、前の開発 DB が残る。
- `data-pull-backup` バックアップを選んでコピーできる。

## How to get to it (user POV)

- アプリの詳細の「バックアップ」と「運用データを開発環境にコピー」。

## Driving it with verify

Preconditions:

- `$V up` した直後。開発 DB はまだない。

- **バックアップ。** `$V state data-before`、`$V goto /apps/1`、`$V click link バックアップ`、`$V click button 今すぐバックアップ`、`$V expect-text バックアップしました`、`$V expect-text 手動 --within .backup-list`、`$V screenshot data-backup`。
- **コピー。** `$V goto /apps/1`、`$V click link 運用データを開発環境にコピー`、`$V click button 開発環境にコピーする`、`$V expect-text 完了 --within .operation--detail --timeout 60`。`$V state data-pull` で、`dummy-memo development` に「運用のメモ」があり、`dummy-memo live` は `data-before` と同じ。
- **バックアップからもう一度。** `$V goto /apps/1/pull/new`、`$V snapshot data-pull-choices` でバックアップの名前（ラジオボタン）を調べ、`$V click radio "<その名前>"`、`$V click button 開発環境にコピーする`、`$V expect-text 完了 --within .operation--detail --timeout 60`。`$V state data-pull-backup` に `saved development databases: development-before-pull-…` が出る。

## Gotchas

- コピーは開発フォルダの DB を置き換える。箱の中の `~/Work/dummy-memo` だけが対象で、利用者の開発 DB には届かない。
- 毎日のバックアップは本番モードの genkan だけが作るので、確かめられない。
