# 並べ替え・表示の設定・一覧から外す

玄関と管理に並ぶ順番と表示名を変え、玄関から隠し、一覧から外せる。どれもサービスには触れない。

## Sub-features

- `organize-move` 「↑」「↓」で順番が変わる。端のボタンは押せない。
- `organize-rename` 表示名を変えられる。
- `organize-hide` 「玄関に表示しない」で、玄関からだけ消える。
- `organize-remove` 一覧から外しても、サービスは動き続け、また追加できる。

## How to get to it (user POV)

- 並べ替えは「管理」。ほかはアプリの詳細の「設定」。

## Driving it with verify

Preconditions:

- `$V up` した直後。

- **並べ替え。** `$V state organize-before`、`$V goto /apps`、`$V click button 玄関を上へ`。`$V state organize-move` で genkan の `position` が 0。
- **名前と表示。** `$V goto /apps/1/edit`、`$V fill 表示名 メモ帳`、`$V click checkbox 玄関に表示しない`、`$V click button 保存`、`$V expect heading メモ帳`、`$V goto /`、`$V expect link メモ帳 --absent`、`$V goto /apps`、`$V expect-text メモ帳`。
- **外す。** `$V goto /apps/1/edit`、`$V click button 一覧から外す --accept`、`$V expect-text "メモ帳 を一覧から外しました"`、`$V screenshot organize-remove`。`$V state organize-remove` で、`dummy-memo.service` の PID が `organize-before` と同じ。
- **また追加できる。** `$V goto /apps/new`、`$V expect-text 運用環境がすでにあります`、`$V click link ダミーのメモを追加する`、`$V click button 追加する`、`$V expect-url /`、`$V expect link ダミーのメモ`。`$V state organize-again` の PID も同じ。

## Gotchas

- genkan 自身は玄関に出ない。設定に「玄関に表示しない」もない。
- 外すと、表示名の変更と操作の履歴は消える。また追加したときの名前はアプリのもの（「ダミーのメモ」）に戻る。
