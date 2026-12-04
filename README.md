# GeoMemo

場所にメモを残し、着いたとき・離れたときに通知する iOS / watchOS アプリ。
設計上の決定は [docs/adr](docs/adr/README.md)、共有（依頼）の仕組みは [docs/sharing.md](docs/sharing.md)。

## テスト

| 種類 | 場所 | 見るもの |
|---|---|---|
| ユニットテスト | `geomemoTests/`、`geomemoWatch Watch AppTests/` | ロジック（判定・移行・読み取りなど） |
| E2E（Maestro） | `.maestro/`、`scripts/e2e.sh` | 画面をたどる確認と、言語・外観・文字サイズ・端末ごとの見た目 |
| XCUITest | `geomemoUITests/` | Maestro では見られないものだけ（下の「Maestro で見ないもの」） |

### E2E（Maestro）の実行

[Maestro](https://maestro.mobile.dev) の CLI が要る（`maestro --version` で確認）。

```sh
scripts/e2e.sh                  # スモーク: 2 通り × smoke タグの flow
scripts/e2e.sh --matrix full    # 全組み合わせ: 16 通り × 全 flow
scripts/e2e.sh --combos "small:ja:dark:ax" --flow .maestro/02_add_memo.yaml   # 1 通り・1 本だけ
scripts/e2e.sh --repeat 3       # 繰り返して不安定さを数える
scripts/e2e.sh --help
```

スクリプトは Debug ビルドを 1 回だけ作り、専用のシミュレーター（`geomemo-e2e-small` / `geomemo-e2e-large`）を作って入れ、
組み合わせごとに `xcrun simctl` で言語・外観・文字サイズを切り替えて flow を流す。シミュレーターは終了時に消す。

| 軸 | 値 | 変え方 |
|---|---|---|
| 端末 | `small` = iPhone SE (3rd generation)、`large` = iPhone 17 Pro Max | `E2E_DEVICE_SMALL` / `E2E_DEVICE_LARGE` |
| 言語 | `ja`、`en` | `E2E_LOCALES` |
| 外観 | `light`、`dark` | `E2E_APPEARANCES` |
| 文字サイズ | `default`、`ax`（`accessibility-large`） | `E2E_SIZES`、`E2E_AX_SIZE` |

- スモーク（既定）は `small:ja:light:default` と `large:en:dark:ax` の 2 通りで、どの軸の値も 1 回は通る。
- かかる時間の目安（M シリーズの Mac、ほかの作業と並行）: スモークは 5〜7 分（ビルド別）、全組み合わせは約 75 分。
  flow 1 本は 20〜50 秒、新しく作ったシミュレーターの最初の 1 回は Maestro のドライバーを入れるぶん 1 分ほど余計にかかる。
- 出力は `e2e-output/`（`.gitignore` 済み）。`results.tsv` に flow ごとの結果と秒数、
  `run<N>/<端末>-<言語>-<外観>-<文字>/` にスクリーンショット（`*.png`）・JUnit の `report.xml`・Maestro のログ。
  見た目の崩れは、このスクリーンショットを組み合わせ同士で見比べて確かめる。

### テスト用の起動モード

flow は `.maestro/subflows/launch-*.yaml` で、次の起動引数を付けてアプリを起動する。
`-UITesting` 以外の `-uiTest…` は `geomemo/UITestConfig.swift` にあり、**DEBUG ビルドにしか入らない**。

| 起動引数 | 効果 |
|---|---|
| `-UITesting` | インメモリのストア（iCloud 同期なし）・スプラッシュなし・評価の依頼なし |
| `-hasCompletedOnboarding YES` | オンボーディングを飛ばす |
| `-seedDemoData` | デモのメモ 5 件を入れる |
| `-noProOverride` | Free として動かす（DEBUG の既定は Pro） |
| `-uiTestLocation <緯度>,<経度>` | 現在地を固定し、位置情報を許可済みとして扱う |
| `-uiTestNotificationsAuthorized` | 通知を許可済みとして扱う |
| `-uiTestOffline` | CloudKit・StoreKit の製品取得・APNs 登録・逆ジオコーディング・Live Activity を行わない |
| `-uiTestDisableAnimations` | アニメーションを止める |
| `-uiTestSyncError` | 起動時に「iCloud にサインインしていない」同期エラーを受けたことにする（設定画面の表示の確認用） |

flow は表示の文言ではなく `accessibilityIdentifier`（`map.addMemo`、`list.row`、`editor.save` など）で操作するので、
翻訳や文言を変えても壊れない。例外は、識別子を付けられないシステムの部品（確認のアラートと、行をスワイプして出るボタンの `Delete|削除`）と、テストデータの題。

### Maestro で見るもの・見ないもの

見るもの（8 本）: 起動と空の状態 / メモの追加 / リストの絞り込みと詳細 / 編集 / 削除 / 検索 / 設定 / Free の上限での Paywall。

見ないもの:

- **アクセシビリティの値**（スライダーの値、「詳細」の要約）と、**StoreKit 構成ファイルが要る確認**（価格の表示・購入）→ `geomemoUITests` に残してある。
- **Apple Watch アプリ** — Maestro は watchOS に対応していない。
- **実際の位置・ジオフェンス・通知の到着、iCloud 同期・共有（CKShare）、ウィジェット・Live Activity** — テスト用の起動モードで止めている。ロジックはユニットテスト、実際の動きは実機で確かめる。
- **地図のタイル・場所の検索候補** — 通信に依るので、スクリーンショットの地図の絵は毎回同じにはならない。
