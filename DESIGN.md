# genkan（玄関） 設計書

家の Linux PC で普段使いしている自作アプリ（shopping、coffee-recipes など）を、1か所で追加・管理・起動するための Rails アプリ。

## 用語

| 用語 | 定義 |
|---|---|
| 自作アプリ | 自分で開発している Rails アプリ。1つの git リポジトリが1つの自作アプリ。genkan 自身も含む |
| 稼働中の自作アプリ | 運用フォルダと systemd のユーザーサービスがすでにある自作アプリ。genkan に追加したかは問わない。一時的に停止していても含む |
| 追加済みの自作アプリ | genkan に追加したもの。ランチャーとダッシュボードに出る |
| 標準手順 | genkan が持つ、運用環境の用意と更新の手順。特別な準備のない Rails アプリに使う |
| 専用手順 | 自作アプリが自分で持つ手順（`bin/setup-live` / `bin/update-live`）。あれば標準手順の代わりに使い、消せば genkan の手順に切り替わる |
| 追加 | 自作アプリを genkan に載せる。稼働中ならそのまま載せ、そうでなければ標準手順か専用手順で運用環境を用意してから載せる |
| 更新 | 運用環境を最新にする。GitHub の方が進んでいれば手元の既定ブランチ（`master` など）に入れ、それを標準手順か専用手順で運用環境に反映する |
| 運用環境 | 実際に毎日使うほうの環境。開発環境の対。「運用 DB」「運用データ」のように組み合わせても使う |
| live | 「運用環境」の英語の名前。フォルダ名（`shopping-live`）、スクリプト名、コードだけで使う |
| 本番モード | Rails の `RAILS_ENV=production` のこと。Rails の設定の話をするときだけ使う |
| 開発フォルダ | 開発に使う git リポジトリ（例：`~/Work/shopping`） |
| 運用フォルダ | 本番モードで動かす worktree（例：`~/Work/shopping-live`） |

- この設計書では「アプリ」を単独で使わず、「自作アプリ」か固有名（genkan、shopping など）で書く。
- genkan を除くときは「genkan 以外の自作アプリ」と書く。
- 画面では短く「アプリ」と表示してよい。並ぶのは追加済みの自作アプリだけなので紛れない。
- コードのモデル `App` は、追加済みの（または追加の途中の）自作アプリを指す。

## 1. 要件

**目的：自作アプリごとに重複している運用の機能を、genkan にまとめる。** 用意（`bin/setup-live`）、更新（`bin/update-live`）、開発環境へのデータのコピー（`bin/pull-live`）、tailnet への公開を genkan が受け持ち、自作アプリからはなくしていく。専用手順は、自作アプリにスクリプトが残っている間だけ使う。

- 手元の開発フォルダから、自作アプリを追加できる。運用環境（本番モード）がまだなければ用意する。
- ダッシュボードで状態を見て、起動・停止・再起動、更新、ログの閲覧、バックアップの管理ができる。
- ランチャーから追加済みの自作アプリを開ける。スマートフォンと PC の両方で使う。
- genkan を意識していない自作アプリも、コードを変えずに追加・更新できる。
- 専用手順を持つ自作アプリでは、それを使う。
- genkan が止まっていても壊れていても、ほかの自作アプリは動き続け、ターミナルから今までどおり操作できる。
- 利用者は自分1人、PC は1台。画面は日本語のみ。tailnet 内だけに公開し、ログインはない（shopping と同じ）。

### ユースケース

| # | ユースケース | 流れ | 端末 |
|---|---|---|---|
| 1 | 自作アプリを開く | ランチャーでアイコンを押す | スマホ・PC |
| 2 | 動いているか確かめる | ダッシュボードで、稼働状態と最終バックアップを一覧で見る | スマホ・PC |
| 3 | 開けないときに直す | 詳細で状態とログを見て、起動か再起動を押す | スマホ・PC |
| 4 | 自作アプリを追加する | 候補の一覧から選び、表示名を確かめて「追加する」を押す。稼働中ならそのまま載り、そうでなければ用意が進む | PC |
| 5 | 変更を運用環境に反映する | コミットの一覧を見て「更新する」を押す。失敗したら出力を見て、PC で直してもう一度行う | スマホ・PC |
| 6 | バックアップを取る | 「今すぐバックアップ」を押す | スマホ・PC |
| 7 | 前のデータに戻す | バックアップを選び、内容を確かめて「この内容に戻す」を押す。違ったら「復元前」を選んで取り消す | スマホ・PC |
| 8 | 運用データで開発する | 今のデータかバックアップを選び、「開発環境にコピーする」を押す | PC |

genkan 自身の更新と再起動も、3 と 5 の操作で行う。

想定しないこと：ほかの人が使う、落ちたときに通知を受け取る、開発サーバーを管理する。

## 2. 自作アプリの要件

genkan のための準備は求めない。`rails new`（Rails 8）の既定の構成なら、標準手順の要件を満たす。
Docker は使わない。`Dockerfile` や Kamal、ONCE 用のファイルは、あっても無視する。

### 2.1 標準手順で追加するための要件

| # | 要件 | 満たさないとき |
|---|---|---|
| 1 | 探す場所の直下にある git リポジトリで、既定ブランチにコミットがある | 候補に出さない |
| 2 | Rails で、`bin/rails` と `Gemfile.lock` がある | 候補に出さない |
| 3 | フォルダ名が英小文字・数字・`-`・`_` だけで、同名のサービスがない（フォルダ名をサービス名に使う） | 追加できない |
| 4 | production の DB がすべて SQLite で、`storage/` の下にある | 追加できない |
| 5 | PostgreSQL、MySQL、Redis など、別に動かすサービスが要らない | 追加できない |
| 6 | Node.js のビルドが要らない（`package.json` がない） | 追加できない |
| 7 | 秘密情報は credentials に入れ、`config/master.key` を開発フォルダに置いている。credentials の値を使っていなければ、鍵はなくてもよい（genkan が `SECRET_KEY_BASE` を作る） | 鍵がなければ警告して続ける |
| 8 | 独自の環境変数を設定しなくても起動する | 追加が失敗する |
| 9 | 必要な Ruby を mise で用意できる | 追加が失敗する |
| 10 | 環境変数 `PORT` で待ち受け、`/up` が成功を返す | 追加が失敗する |
| 11 | `config.hosts` を設定している場合は、`*.ts.net` を許可している | 追加はできるが、ブラウザで開けない |

1〜7 は追加の前に調べ、追加画面に結果を示す。8〜10 は実行して初めて分かるので、失敗したら操作の履歴に出力を残す。11 は追加の最後に、公開用のホスト名を付けた要求を送って確かめる。

### 2.2 あるとよいもの（なくても追加できる）

| あるもの | 使いみち | ないとき |
|---|---|---|
| `public/icon.png` | ランチャーのアイコン | 名前の頭文字を表示する |
| PWA の manifest の名前 | 表示名の初期値 | フォルダ名を使う（どちらも genkan で変えられる） |
| `config/puma.rb` の Solid Queue の設定 | ジョブを Puma の中で動かす | ジョブは動かない |

### 2.3 専用手順の要件

標準手順に合わない自作アプリは、`bin/setup-live` と `bin/update-live` を用意すれば追加できる。2.1 の要件のうち、1〜3 は同じく必要で、4〜9 はスクリプトの責任とする。

- 開発フォルダで、引数なし・入力待ちなしで実行できる。
- 成功したら終了コード 0、失敗したら 0 以外を返す。何度実行してもよい。
- フォルダ名と同じ名前の systemd のユーザーサービスを作る。
- `bin/update-live` は、更新の前に DB をバックアップする。
- ユニットに `Environment=PORT=` がある。
- tailnet への公開（`https://<マシン名>.<tailnet>.ts.net:4<PORT>/`）は、自分で行っても、genkan に任せてもよい（5章の「tailnet への公開」）。

### 2.4 稼働中の自作アプリを追加するための要件

どのように用意したかは問わない。

- systemd のユーザーサービスとして動き、ユニットに `WorkingDirectory` と `Environment=PORT=` がある。
- `WorkingDirectory` が、開発フォルダの git worktree である。
- `/up` が成功を返す。`https://<マシン名>.<tailnet>.ts.net:4<PORT>/` で開けなければ、追加したあとに genkan で公開する。

shopping と coffee-recipes はこの要件を満たす（実機で確認済み）。`bin/setup-live` や `bin/update-live` はなくてよい。更新のときは、今のサービスと DB の場所をそのまま使う。

## 3. 画面

### ランチャー（トップページ `/`）
- アイコンと名前を並べる。タップするとその自作アプリを開く。genkan 自身は出さない。
- 止まっている自作アプリは薄く表示し、タップするとダッシュボードの詳細へ移る。
- 並び順はダッシュボードの ↑↓ で変えられる。隠すこともできる。
- ホーム画面に追加できるようにする（PWA の manifest）。

### ダッシュボード（`/apps`、画面での表示は「管理」）
- 追加済みの自作アプリごとに、稼働状態、運用中のコミット、未反映のコミット数、最終バックアップの日時を表示する。
- 異常（サービスの失敗、`/up` が応答しない、毎日のバックアップが途切れたか一度も作れていない、genkan からの前回の更新が失敗した）を目立たせる。
- 動き始めて30秒までは、`/up` が応答しなくても「起動中」とする。
- 異常終了して自動の再起動を待っている間は「異常終了」とする。この間も、詳細から停止できる。

### 自作アプリの詳細（`/apps/:id`）
- 起動・停止・再起動。停止しても自動起動の設定は変えないため、次のログイン時（linger が有効なら PC の起動時）にまた起動する。
- genkan 自身には「停止」を出さない。止めると、画面から起動し直せなくなるため。
- 更新：運用環境にまだないコミットの一覧を見てから実行する。GitHub にだけあるものも含め、印を付けて区別する。進み具合を表示する。
- ログ：`journalctl` の直近200行。
- バックアップ：一覧の表示と、手動での作成。選んだものの内容に運用データを戻せる。genkan 自身だけは画面から戻さない。
- 運用データを開発環境にコピー：今のデータかバックアップを選び、開発 DB を置き換える。
- 操作の履歴：いつ何を実行し、成功したか。出力も見られる。

### 追加（`/apps/new`）
- 「探す場所」の直下にある git リポジトリのうち、worktree でないものを候補として表示する。
- 探す場所は PC 上の設定で指定する。既定は `~/Work` で、`~/Projects` などに変えたり、複数指定したりできる。画面には今の設定を表示するだけで、変更はできない（6章を参照）。
- 稼働中のものは、探す場所の外にあっても候補に出す。フォルダの場所は systemd のユニットと worktree の情報から分かるため。
- ボタンは「追加する」1つ。稼働中かどうかは genkan が見分け、稼働中ならサービスに触れずに載せる。追加できないものは、理由を付けて表示する（2.1）。
- 「追加する」を押すと確認画面を出す。表示名を変えられ、内容を確かめて実行する。
- ブラウザのフォルダ選択ダイアログは使わない。選べるのが画面を見ている端末のフォルダで、PC 上のパスも得られないため。
- 追加済みのもの、Rails でないもの、運用フォルダは一覧に出さない。
- 探す場所の下の階層までは調べない。見つからないときのために、探す場所の設定方法を画面に示す。
- 稼働中でないときは、標準手順と専用手順のどちらを使うか、使うポートを、確認画面に表示する。
- 追加の前に `config/master.key` の有無とポートの重複を確かめ、足りないものを表示する。
- sudo が必要な設定と Tailscale の管理コンソールでの設定は、画面に手順を示し、手で行う。

## 4. 設計（Rails-way）

37signals の Campfire / Writebook / Fizzy を参考にする。書き方の基準は Fizzy の `STYLE.md`。

### 4.1 方針
- コントローラーは薄くし、意図の分かるモデルのメソッドを直接呼ぶ（`@app.restart`、`@app.upgrade`）。`app/services` は作らない。
- 操作は独自のアクションではなく、リソースの CRUD で表す（起動は `run` の作成、停止は `run` の削除）。
- モデルの機能は concern に分ける（Fizzy の `Card::Closeable` と同じ形）。DB に保存しないものは素の Ruby クラスで `app/models` に置く。
- ジョブは薄くし、処理はモデルに書く。予約する側は `_later`、実行する側は `_now` を付ける。
- `!` は、`!` のない対になるメソッドがあるときだけ付ける。`private` の下は字下げする。早期 return より if / else を優先する。
- テストは Minitest と fixtures。外部コマンドの差し替えには、3つのアプリと同じ `mocha` を使う。
- 採用しないもの：`Account`、ログイン、権限（利用者が1人のため）。

### 4.2 モデル

```
App        (name, service, source_path, procedure, position, hidden, seed_on_upgrade, added_at)
Operation  (app_id, kind, status, message, port, started_at, finished_at)
```

- `App has_many :operations, dependent: :destroy`
- `App#procedure`：enum `standard` / `custom`
- `Operation#kind`：enum `add` / `upgrade` / `start` / `stop` / `restart` / `backup` / `restore` / `pull` / `publish` / `unpublish`
- `Operation#status`：enum `processing` / `completed` / `failed`。`message` に失敗の理由を入れる
- `Operation#port`：標準手順で追加するときに割り当てたポート。サービスができるまでの間、実行中の操作のものを、ほかの追加に割り当てない

| concern | メソッド |
|---|---|
| `App::Addable` | `add`、`added?` |
| `App::Upgradable` | `upgrade`、`pending_commits`、`incoming_commits`、`fetch`、`upgrade_blocker`（更新できない理由）、`pull_blocker`（GitHub の変更を入れられない理由）、`failed_upgrade` |
| `App::Runnable` | `start`、`stop`、`restart`、`running?`、`stoppable?`（genkan 自身は false） |
| `App::Backupable` | `back_up`、`backups` |
| `App::Restorable` | `restore`、`restorable?`（genkan 自身は false）、`restore_blocker`（戻せない理由）、`migrations_to_apply` |
| `App::Pullable` | `pull`、`data_pull_blocker`（コピーできない理由） |
| `App::Publishable` | `publish`、`unpublish`、`publishable?`、`published?` |
| `App::Positioned` | `move_to` |
| `Operation::Detached` | `launch`（切り離して実行）、`settle`（結果の確定）、`output` |

更新のメソッドは `upgrade` とする。`update` は Active Record のメソッドと重なるため。

| 素の Ruby クラス | 役割 |
|---|---|
| `Source` | 探す場所にある自作アプリの候補。2.1 の要件を調べ、足りない理由を返す |
| `Unit` | systemd のユニットの状態・設定・ログを読み、起動・停止する |
| `Unit::EnvironmentFile` | ユニットの `EnvironmentFile=` で読み込むファイルを読む |
| `Repository` | git のコミットと worktree を調べる |
| `Backup` | バックアップのファイル1つ |
| `SchemaVersions` | DB に適用済みのマイグレーションの番号を読む |
| `Command` | 外部のコマンドを、シェルを通さずに実行する |
| `DevelopmentDatabase` | 開発 DB の場所と、使用中かどうかを調べる |
| `Publication` | 専用手順の自作アプリを genkan が公開する設定（drop-in） |
| `Tailnet` | tailnet 上のホスト名と、接続中かどうか、`tailscale serve` で使用中のポートを調べる |
| `LiveUrl` | genkan の運用環境の URL を組み立て、開けない理由を調べる（`bin/rails genkan:url`） |
| `Port` | 7201〜7299 から空いているポートを選ぶ |
| `Source::DatabaseConfiguration` | 自作アプリの `database.yml` を別のプロセスで読む（genkan の環境変数を見せない） |

保存するものと、しないもの：
- 運用フォルダ、ポート、DB の場所は保存せず、systemd のユニットの `WorkingDirectory` と、`Environment` か `EnvironmentFile` から読む（`DATABASE_PATH` がなければ、DB は `storage/production.sqlite3` とみなす）。
- 稼働状態、コミット、バックアップの一覧も保存せず、表示するときに調べる。
- 手順の種類（`procedure`）は追加のときに決めて保存する。標準手順で追加したあとに `bin/update-live` が追加されても使わない。DB の場所が変わり、データが消えたように見えるのを防ぐため。
- `custom` のものは、反映するコミットに `bin/update-live` があればそれで、なければ genkan の `script/update-standard` で更新する。このときはサービスと同じ環境変数を渡すので、DB を移す必要はない。
- 実行する `bin/update-live` は、開発フォルダで開いているもの。別のブランチを開いているなどで、反映するコミットのものと違えば更新しない。
- 追加を始めた時点で `App` を作り、成功したら `added_at` を入れる。`added_at` があるものが「追加済みの自作アプリ」。失敗したものは追加画面に残し、やり直せるようにする。開発フォルダを移したものを追加し直したときは、サービスの名前で見分けて、前の `App` を引き継ぐ。
- 名前とアイコンの初期値は 2.2 のとおり。
- 1つの自作アプリに対して同時に実行できる操作は1つだけ。DB の一意制約で守る。ターミナルで直接実行した `bin/update-live` までは防げないので、更新の確認画面に「更新中はターミナルで実行しない」と表示する。

### 4.3 ルーティング

```ruby
root "launchers#show"                                # ランチャー

# index はダッシュボード、new は候補の一覧、create は追加、destroy は一覧から外す
resources :apps do
  scope module: :apps do
    resource  :run,        only: %i[ create destroy ]   # 起動／停止
    resource  :restart,    only: :create                # 再起動
    resource  :upgrade,    only: %i[ new create ]       # 未反映のコミットの確認／更新
    resource  :log,        only: :show
    resource  :icon,       only: :show
    resource  :position,   only: :update                # ランチャーの並び順
    resource  :publication, only: %i[ create destroy ]  # genkan での公開／公開の解除
    resource  :pull,       only: %i[ new create ]       # 運用データを開発環境にコピー
    resource  :restoration, only: %i[ new create ]      # バックアップの内容に戻す
    resources :backups,    only: %i[ index create ]
    resources :operations, only: %i[ index show ]       # 操作の履歴と出力
  end
end
```

- `Apps::` のコントローラーは、共通の concern `AppScoped` で `@app` を読み込む。
- 一覧から外す操作は genkan の表示から外すだけで、サービス・フォルダ・データには触れない。

### 4.4 スタイリング（BEM）

CSS フレームワークを使わない素の CSS を、BEM（`block__element--modifier`）で書く。Campfire / Writebook / Fizzy も BEM の命名を使っている。

- 名前は小文字とハイフン。element は1段だけにする（`app-card__status-icon`。`app-card__status__icon` とは書かない）。
- 状態と種類は modifier で表す。modifier は必ず元のクラスと一緒に付ける（`class="app-card app-card--stopped"`）。
- 部品の中の要素は、タグ名や ID ではなく element のクラスで指定する。
- 色や余白は CSS 変数にする。ダークモードは変数の値を切り替えて対応する。
- Stimulus との結び付けは `data-controller` などの属性で行い、CSS のクラスを目印に使わない。

shopping に揃えるところ：
- ネストは使わず、フラットに書く。
- `application.css` 1ファイルを `/* ===… */` の区切りで分け、レスポンシブは末尾にまとめる。
- 共通のブロック名と変数名（`button`、`flash`、`empty-state`、`form-input`、`--color-text-muted`、`--color-accent-soft`、`--radius-md` など）。

Fizzy から取り入れないもの：CSS のネスト、`@layer`、部品ごとのファイル分割、`txt-small` のようなユーティリティクラス。画面が少なく、shopping と行き来しやすいことを優先する。

| ブロック | 使う場所 | element と modifier の例 |
|---|---|---|
| `launcher` | ランチャー | `launcher__link`、`launcher__name`、`launcher__item--stopped` |
| `app-card` | ダッシュボード | `app-card__name`、`app-card__detail`、`app-card--alert` |
| `app-icon` | アイコン | `app-icon--initial`（頭文字） |
| `status` | 稼働状態の表示 | `status--running`、`status--starting`、`status--stopped`、`status--failed`、`status--unresponsive` |
| `commit` | 更新の内容 | `commit__subject`、`commit__badge`、`commit--blocked` |
| `operation` | 操作の履歴 | `operation__time`、`operation__status`、`operation--failed` |
| `source` | 追加画面の候補 | `source__path`、`source__reason`、`source--unavailable` |
| `backup` | バックアップの一覧 | `backup__time`、`backup__kind`、`backup__action` |
| `log` | ログと出力 | `log--tail`（末尾から見せる） |

## 5. 操作の実行

### 標準手順
運用環境の用意（追加のとき）：
1. 開発フォルダの隣に `<名前>-live` という worktree を作り（例：`~/Projects/foo` なら `~/Projects/foo-live`）、`config/master.key` をコピーする。
2. `bundle install`、`assets:precompile`、`db:prepare` を本番モードで行う。DB を新しく作るときは、Rails の動作としてシードも投入される。
3. 7201〜7299 から未使用のポートを割り当て（停止中のサービスのポートも、ユニットの `PORT` を調べて避ける。待ち受け中のポート、`tailscale serve` で使用中のポート、ほかの追加に割り当てたポートも避ける）、systemd のユーザーサービスを作って起動し、`/up` で確かめる。

途中で失敗したら、直してコミットし、追加画面からやり直す。作りかけの worktree は、直したあとのコミットに合わせて使う。サービスまでできていても、稼働中とはみなさず、同じポートで用意し直す（運用フォルダを消していれば、別のポートになる）。`db:prepare` に失敗したら、そこで作った DB は消す。残すと、やり直しでシードが投入されないため。

更新：DB のバックアップ → 既定ブランチへの切り替え → gem・アセット → アプリが使う DB の確認 → マイグレーション → サービスの再起動 → `/up` で確認 → シード。

- バックアップする DB がないときと、アプリが使う DB がバックアップしたものと違うときは、DB に触れずに止める。
- `Gemfile.lock` は書き直させず、古ければ失敗にする（`BUNDLE_FROZEN`）。運用フォルダに変更が残ると、次から更新できなくなるため。
- マイグレーションより前に失敗したら、元のコミットに戻して起動し直す。PC の終了などで止められたときも同じ。起動し直すのは、更新の間に初めて開いた画面が、新しいコミットのテンプレートを読み込んでいるため。
- マイグレーションより後の失敗では戻さない（DB だけが新しくなるのを避けるため。更新前のバックアップが残る）。
- シードは、設定で「更新のたびにシードを投入する」を選んだ自作アプリだけに投入する（coffee-recipes のように `db/seeds.rb` を正とするもの）。再起動のあとに行うので、失敗しても新しいコードと DB で動き続け、シードが登録したジョブは新しいワーカーが受け取る。
- 動いているもののフォルダをそのまま書き換えるので、起動してからまだ開いていない画面は、更新の間だけエラーになることがある。

自作アプリに手を加えないための決まり：
- サービスは `bin/dev` ではなく `bin/rails server -b 127.0.0.1` を直接起動する。`--tailscale` に対応していない `bin/dev` が多いため。
- `tailscale serve` の設定と解除は、サービスの起動後と停止後の処理（`ExecStartPost` / `ExecStopPost`）で行う。genkan が止まっていても各自作アプリは開ける。
- DB は運用フォルダの `storage/` に、Rails の既定のまま置く。`DATABASE_PATH` を読まない自作アプリが多いため。運用フォルダを消すとデータも消えるので、genkan からは消さない。
- `SOLID_QUEUE_IN_PUMA=true` を渡し、ジョブを Puma の中で動かす。
- バックアップは `~/.local/share/<名前>/backups/` に置く。毎日のバックアップは、追加済みの自作アプリすべての分を genkan が作り、30日分を残す。`DATABASE_PATH` で DB の場所を決めているものは、DB の隣の `backups/` に置く。PC がついていることの多い 12:00 に作る。その時刻に PC が動いていない日は作られない。対象は本体の DB のみで、Active Storage の添付ファイルは含まない。

専用手順では、運用フォルダの場所は自作アプリ側の決まりに従う（shopping の既定は `~/Work/shopping-live`）。

### tailnet への公開
| 自作アプリ | 公開するもの |
|---|---|
| 標準手順 | サービスの `ExecStartPost` / `ExecStopPost`（追加のときに genkan が書く） |
| 専用手順 | 初めは自作アプリ自身（`bin/dev --tailscale` など）。設定画面の「genkan で公開する」で genkan に切り替えられる |
| genkan 自身 | `bin/dev --tailscale` |

- 専用手順のものを genkan で公開するときは、`~/.config/systemd/user/<名前>.service.d/genkan.conf`（systemd の drop-in）に `ExecStartPost` / `ExecStopPost` を足す。`bin/setup-live` がユニットを書き直しても残り、genkan が止まっていても働く。状態は DB に保存せず、このファイルの有無で判断する。
- ポートはユニットの環境変数 `PORT` を参照させる。
- 有効にするときは再起動しない。やめるときは公開を解除して再起動し、自作アプリ自身の公開があればそれに戻す。
- 切り替えの間は両方が公開してもよい。同じ内容の設定で、同じサービスの起動と停止に合わせて働くため。
- 自作アプリから公開の処理を外す順番：genkan で公開する → `bin/setup-live` の起動コマンドから `--tailscale` を外して実行し直す → 玄関から開けることを確かめる。`bin/dev --tailscale` は開発用に残してよい。

### 追加と更新、genkan 自身の再起動は、genkan のプロセスから切り離す
`systemd-run --user` で一時的なユニットとして、標準手順か専用手順のスクリプトを `mise exec` 経由で実行する。出力と終了コードはファイルに書き、画面はそれを読む。`PATH` と `LANG=C.UTF-8` だけを渡す（`LANG` がないと、Ruby のスクリプトが日本語のコミットの件名を読めずに失敗する）。genkan の手順で更新するときと、バックアップの内容に戻すときだけは、対象のサービスの `Environment` と `EnvironmentFile` も渡し、シードなどがサービスと同じ設定で動くようにする。切り離す理由は次の2つ。

1. **環境変数を引き継がせない。** 専用手順の `bin/setup-live` / `bin/update-live` は、環境変数 `DATABASE_PATH` があればそれを対象の DB とみなす。genkan 自身も `DATABASE_PATH` 付きで動くため、そのまま子プロセスで呼ぶと、shopping の更新が genkan の DB に対して行われてしまう。
2. **自分自身を更新、再起動できるようにする。** 子プロセスのままだと、genkan のサービスを再起動した時点で、更新の処理や `systemctl` も一緒に止められる。

### 進み具合と結果
- `Operation` を作り、その場で `systemd-run` を呼ぶ。出力と終了コードは、genkan の DB と同じフォルダの `operations/<id>/` に書く。
- 実行中の画面は2秒ごとに読み直す。前の読み直し（30秒まで）や、利用者が始めた移動・送信が進んでいる間は待つ。genkan 自身の更新ではサーバーが一度止まるので、`/up` が応答するときだけ読み直す。
- 結果は、画面を開いたとき、次の操作を始めるとき、毎分のジョブのどれかで、終了コードのファイルから確定する。
- 終了コードを残さずに止まっていたら（PC の電源が切れたなど）「失敗」にし、次の操作をできるようにする。
- 起動・停止・再起動はすぐ終わるので、切り離さずに実行する。長くかかっても終わるまで待ち、途中で genkan が再起動したときだけ「失敗」にする。
- genkan 自身の再起動だけは切り離し、進み具合の画面を表示し終えるように、1秒待ってから行う。

### 更新の対象
「更新」ボタン1つで、次の2段階を続けて行う。

1. **手元の既定ブランチを GitHub に合わせる**（GitHub の方が進んでいるときだけ）
2. **運用環境に反映する**（標準手順か専用手順）

1 は、早送りできて、作業中の変更に触れないときだけ行う。

| 開発フォルダの状態 | 1 の行い方 |
|---|---|
| 既定ブランチを開いていて、未コミットの変更がない | `git merge --ff-only origin/<既定ブランチ>` |
| 別のブランチを開いている | `git fetch . origin/<既定ブランチ>:<既定ブランチ>`。作業中のファイルは変わらない |
| 既定ブランチを開いていて、未コミットの変更がある | 行わない |
| 既定ブランチを、別の worktree で開いている | 行わない。git がブランチを進めさせないため |
| 手元と GitHub の両方に、相手にないコミットがある | 行わない |

- 1 を行えないときは、更新の確認画面で理由を示し、「手元のコミットだけで更新する」を選べるようにする。GitHub につながらないときも同じ。
- GitHub の状態は `git fetch` で確かめる。1時間ごとの定期実行と、更新の確認画面を開いたときに行う。60秒で打ち切り、つながらないときと同じに扱う。リンクに触れただけで動かないように、Turbo の先読みは使わない。
- 実行するときは GitHub を取り直さず、確かめてあるところまでを反映する。確認していないコミットが入るのをできるだけ防ぐため。
- 認証の入力待ちで止まらないように、`GIT_TERMINAL_PROMPT=0` を付ける。SSH でも入力待ちにせず失敗させる（`BatchMode=yes`）。認証が要る非公開リポジトリは、PC 側で認証を設定しておく。
- リモートの `origin` がない自作アプリでは、手元のコミットだけで更新する。

### 手動のバックアップ
- `VACUUM INTO` で、その自作アプリのバックアップ用フォルダの `manual-YYYYMMDD-HHMMSS.sqlite3` に作る。
- 既存の自動削除（`YYYY-MM-DD` と `production-*`）の対象にならない名前にする。最新10件を残す。

### バックアップの内容に戻す
手順の種類によらず、`script/restore-live` が行う。

1. 選んだファイルのコピーを DB の隣に作り、壊れていないことを確かめる。
2. `DATABASE_URL` でアプリをコピーに向け、本当にコピーを使うことを確かめてから `db:prepare` を流す。ここまでサービスは動いたまま。
3. サービスを止め、今の DB を `before-restore-YYYYMMDD-HHMMSS.sqlite3` に残す（最新10件。戻した内容のファイルは古くても消さない）。
4. 名前の変更だけでコピーと差し替え、起動して `/up` で確かめる。

- 途中で失敗したり止められたりしたら、3 で残したものに戻して起動し直す。電源が切れたときや強制終了では戻せないが、DB の場所には元の DB か、できあがった DB のどちらかがある。サービスは止まったままのことがある。
- `-wal` は消さない。まだ DB に入っていない変更があるため、SQLite に取り込ませる。それでも残っていれば、ほかで開いているので差し替えない。
- 今の DB が壊れていても戻せるように、`VACUUM INTO` で読めなければ `.backup` でそのまま写す。
- 利用者が止めていたものは、止めたままにする。異常終了していたものは起動する。
- 片方の DB だけに適用済みのマイグレーションが、運用中のコードになければ戻さない。スキーマをそろえられないため。
- キャッシュとキューの DB、Active Storage の添付ファイルは変えない。待っているジョブが、戻したあとにないデータを指すことがある。
- genkan 自身は対象にしない。操作の履歴も戻り、行っている復元の記録まで消えるため。

### 運用データを開発環境にコピー
手順の種類によらず、すべての自作アプリで使える。`bin/pull-live` があっても使わない（shopping のものと同じ考え方で、genkan の `script/pull-live` が行う）。

1. 開発環境の Rails が起動することを確かめる（gem の不足や壊れた変更があれば、DB に触れずに終わる）。
2. 今の開発 DB を `development-before-pull-YYYYMMDD-HHMMSS.sqlite3` に残す（最新5件）。
3. 選んだ DB を `VACUUM INTO` でコピーし、開発 DB と置き換える。運用環境の側は読むだけ。
4. 環境の記録を `development` にし、マイグレーションを流す。`db/schema.rb` は元の内容に戻し、開発フォルダに変更を残さない。

- 開発 DB の場所は `config/database.yml` の `development` から読む。SQLite で、開発フォルダの中にあるものだけを対象にする。
- 開発サーバーやコンソールが DB を使っている間は行わない。
- コピーするのは本体の DB だけで、Active Storage の添付ファイルは含まない。
- 途中で失敗したら出力を見て直す。元の開発 DB は 2 のファイルから戻せる。

## 6. 安全のための決まり

genkan を開ける端末は、PC 上のコマンドを実行できることになる。shopping より影響が大きいので、次を守る。

- 画面からコマンドやパスを自由に入力させない。実行するのは決まった操作だけで、対象は候補の一覧から選ぶ。候補を探す場所も画面からは変えられない。
- コマンドは配列で渡し、シェルを通さない。
- 変更を伴う操作は POST などで受け、CSRF 対策とホスト名の制限を有効にしておく。
- Puma は `127.0.0.1` で待ち受け、Funnel は使わない。
- ほかの人の端末を tailnet に入れるときは、先に ACL でこの PC へのアクセスを制限する。

## 7. 技術と運用

- Rails 8、SQLite、Hotwire、importmap、素の CSS（BEM。4.4 を参照）。
- Omarchy で使う。固有の機能には依存しない。
- 公開リポジトリ、MIT ライセンス。実際の tailnet 名、マシン名、秘密情報はコードや文書に書かない。
- 名前：リポジトリとサービスは `genkan`、画面とホーム画面のアイコンの表示名は「玄関」。
- フォルダと DB：shopping と同じ規則で `~/Work/genkan-live` と `~/.local/share/genkan/production.sqlite3`。
- 秘密情報：genkan は credentials と `config/master.key` を使わない。`bin/setup-live` が `SECRET_KEY_BASE` を作り、`~/.config/genkan/secrets/genkan.env` に置く（本人だけが読める）。標準手順で鍵のない自作アプリの分も同じフォルダに置く。
- 探す場所の設定：`~/.config/genkan/env` に `GENKAN_SOURCE_DIRS=/home/<ユーザー>/Work:/home/<ユーザー>/Projects` のように書く（`:` 区切りの絶対パス）。systemd のユニットが `EnvironmentFile=-%h/.config/genkan/env` で読むので、変えたら genkan を再起動する。ユニットに直接書かないのは、`bin/setup-live` がユニットを書き直すため。ファイルがなければ `~/Work` を使う。
- ポート：genkan は 7000 番台を使い、手で決めている 3000 番台（shopping、coffee-recipes）と分ける。tailnet 側は今と同じく頭に `4` を付ける。

| 使うもの | ポート | tailnet 側 |
|---|---|---|
| genkan（開発／運用） | 7100／7101 | 47100／47101 |
| 標準手順で追加した自作アプリ（運用） | 7201〜7299 を順に割り当てる | 47201〜47299 |
| coffee-recipes（開発／運用。変更しない） | 3000／3001 | 43000／43001 |
| shopping（開発／運用。変更しない） | 3100／3101 | 43100／43101 |

- genkan 自身も、自分の `bin/setup-live` でターミナルから用意し、稼働中の自作アプリとして genkan に追加する。
- テストでは git は一時フォルダの本物を使い、ほかの外部コマンド（systemctl、systemd-run、tailscale など）は差し替える。

## 8. やらないこと

- 画面からの genkan 自身の復元、自作アプリの削除（アンインストール）
- GitHub の URL からの追加
- Docker や ONCE で動かすアプリの管理
- 複数の PC の管理、複数人での利用、インターネットへの公開
- 異常の通知（必要になったら検討する）

## 9. 自作アプリの運用の機能を genkan に移す

coffee-recipes、shopping の順に、自作アプリから運用の機能を消していく。サービス、DB、ポート、URL は今のまま使う。

| 自作アプリのもの | genkan での代わり | 消す前に行うこと |
|---|---|---|
| `bin/update-live` | 更新 | シードを正とする coffee-recipes では、先に設定の「更新のたびにシードを投入する」を選ぶ |
| `bin/setup-live` | 追加（まだ運用環境がないとき） | なし |
| `bin/pull-live` | 運用データを開発環境にコピー | なし |
| 毎日のバックアップのジョブ | 毎日のバックアップ | genkan が作った日を確かめる |
| サービスの `bin/dev --tailscale` | genkan で公開する | 切り替えて、ユニットの `ExecStart` から `--tailscale` を外す。`bin/dev` のオプションは開発用に残してもよい |

消したあとに別の PC で一から用意すると、標準手順になり、DB は `<名前>-live/storage/` に置かれる。

genkan 自身は自分の `bin/setup-live` / `bin/update-live` を持ち続ける。genkan が動いていないときにも用意と更新ができるようにするため。
