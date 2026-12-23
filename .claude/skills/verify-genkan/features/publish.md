# tailnet への公開

専用手順のアプリを genkan の設定で公開し、やめることができる。箱の中の `tailscale` は代役なので、確かめられるのは「正しい呼び出しと設定ファイルが作られること」まで。

## Sub-features

- `publish-on` 再起動せずに公開され、「genkan が公開」になる。
- `publish-restart` 再起動しても公開が続く。
- `publish-off` やめるとアプリが再起動し、公開が消える。

## How to get to it (user POV)

- アプリの詳細の「設定」。

## Driving it with verify

Preconditions:

- `$V up` した直後。

- **公開する。** `$V state publish-before`、`$V goto /apps/1`、`$V click link 設定`、`$V click button "genkan で公開する"`、`$V expect-text "genkan が公開"`。`$V state publish-on` で公開に `43201`、PID は `publish-before` と同じ。`$V exec cat .config/systemd/user/dummy-memo.service.d/genkan.conf` に `ExecStartPost` と `ExecStopPost`。
- **再起動。** `$V click button 再起動`、`$V expect-text 動作中 --timeout 20`。`$V state publish-restart` に `43201` が残る。
- **やめる。** `$V goto /apps/1/edit`、`$V click button "genkan での公開をやめる" --accept`、`$V expect-text 動作中 --timeout 20`、`$V expect-text 公開されていません`。`$V state publish-off` の公開が `(none)`。
- **証拠。** `$V exec cat .box/tailscale.log` に、公開と解除の呼び出しが並ぶ（`down` のときに証拠にも保存される）。

## Gotchas

- 代役は必ず成功する。本物の失敗（Serve が無効、権限がない）は確かめられない。
- 「genkan が公開」と出ても、tailnet には公開されていない。スマートフォンから開けたことにはならない。
