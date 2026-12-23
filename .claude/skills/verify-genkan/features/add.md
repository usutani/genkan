# アプリの追加

`~/Work` の Rails アプリを一覧から選ぶと、運用フォルダ、DB、サービス、公開の設定までを用意して起動する。対応していないアプリには理由が出る。

## Sub-features

- `add-list` 追加できるアプリと、できないアプリの理由が並ぶ。追加済みのものは出ない。
- `add-confirm` 表示名、用意する場所、ポートを確かめられる。
- `add-run` 標準手順で用意し、「完了」になる。
- `add-open` 玄関に出て、開ける。

## How to get to it (user POV)

- 「管理」の「追加」を押す。アプリが 1 つもないときは、玄関の「アプリを追加」からも開ける。

## Driving it with verify

Preconditions:

- `$V up` した直後。

- **一覧。** `$V state add-before`、`$V goto /apps`、`$V click link 追加`、`$V snapshot add-list`。「ダミーの本棚」に「運用環境を用意します」、「ダミーのPostgreSQL」に「追加できません：PostgreSQL を使っています」。「ダミーのメモ」はない。
- **確認。** `$V click link ダミーの本棚を追加する`、`$V snapshot add-confirm`。`~/Work/dummy-books-live` とポート 7201。
- **追加。** `$V click button 追加する`、`$V expect-text 完了 --within .operation--detail --timeout 60`。`$V state add-after` で、`dummy-books.service active … enabled port=7201`、シードの入った DB、公開に `47201`。
- **開く。** `$V click link 玄関へ`、`$V screenshot add-open`、`$V click link ダミーの本棚`、`$V expect-text "dummy-books-live 版1"`。

## Gotchas

- `add-open` で開くのはダミー自身のページで、genkan のヘッダーはない。戻るには `goto /`。
- 空の玄関（「アプリがまだありません。」）は初期状態にない。確かめるには、先に「ダミーのメモ」を一覧から外す。
- `bin/setup-live` を持つアプリの追加は確かめられない。
