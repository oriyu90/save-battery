# save-battery 保守メモ

このファイルは公開物(README/紹介サイト)には出さない保守向け情報を集約する。

## バージョンアップ時に更新すべき箇所

| 箇所 | 内容 |
| --- | --- |
| `scripts/build-app.sh` | `VERSION` のデフォルト値(1.0.0) |
| `Sources/SaveBattery/Backend.swift` | `isNativeLimitSupportedOS` の26.4判定(将来OSで仕様変更があった場合) |
| `Resources/ja.lproj/Localizable.strings` / `en.lproj` | UI文言を追加した場合は **両方必ず** 更新 |
| `Tests/SaveBatteryTests/LogicTests.swift` | Backend選択・pmsetパースの仕様変更時 |
| `README.md` / 紹介サイト | バージョン・機能一覧・スクリーンショット |

## 実機検証の記録(2026-09-20 / macOS 27.0・M1 Max)

- `pmset -g battlimit` の読み取りは公開CLIで動作。「No battery level limits set」=未設定(100%扱い)
- `pmset battlimit N` の書き込みセッターはCLIに存在しない(usage エラー。既知のroot必須キーとはエラー種別が異なる)
- IOPSのキーは macOS 27 で `Current Capacity` / `Type=InternalBattery` / `Is Charging` / `Is Charged` を使用(kIOPS系のCマクロはSwiftから不可視)
- AppleSmartBatteryは `BatteryData` 辞書配下に `NominalChargeCapacity` / `DesignCapacity` を持つ(トップレベルの `MaxCapacity` はパーセント値)
- `ActionKit.SetBatteryChargeLimitAction` は macOS 26.4+ で存在を確認(metadadata抽出)。パラメータは `limit`(ChargeLimit列挙)+ `setUntilTomorrow`(Bool)
- `shortcuts run <name> --input-path -` でstdinをショートカット入力として渡せる(未存在ショートカット時のエラーメッセージで構文は検証済み)
- 電源抜去→放電状態へのイベント駆動遷移を実機でライブ確認(95% on battery表示)

## 既知の未検証項目

- **Shortcuts経由の実際の充電上限変更E2E**: ユーザーがショートカット「Save Battery」を作成して初めて検証可能。アプリ側は `shortcuts list` での検出→`shortcuts run --input-path -` 実行→`pmset -g battlimit` で検証という流れを実装済み。検証時はメニューで80%を選び `pmset -g battlimit` が80になることを確認すること
- 充電上限設定中の5%ヒステリシス挙動(Apple仕様に依存、アプリは関与しない)
- macOS 26.4〜26.6 での動作(26.7/27の低レベル変更が26.4〜26.6に入っていない前提。probe設計によりOS番号に依存しない)

## 今後の開発予定

- 2.1: 電源アダプタ制御(CHIE書き込みが将来のOSで再許可された場合の AdapterControlBackend 追加)
- 2.2: Appleが充電上限の公開API(AppIntents以外)を追加した際のBackend差し替え — `ChargeLimitBackend` プロトコルと `BackendSelector` はそのために分離済み
- MultiShortcuts: 複数ショートカット名の候補リスト対応
- GitHub Actions での release 自動化ワークフロー

## リリース手順

1. `VERSION=x.y.z scripts/build-app.sh`(BUILD_DMG=1 でDMGも生成)
2. `swift test`(Xcodeツールチェーン)を通す
3. 実機で `--print-diagnostics` とメニュー動作を確認
4. git tag `v{x.y.z}` を付けてpush
5. `gh release create v{x.y.z}` でDMGを添付、リリースノートに ad-hoc署名/未公証 である旨とGatekeeperの許可手順を必ず記載

## 紹介サイト

- `oriyu90/studio-rizi` の `website/projects/save-battery/`(4言語)
- slug: `save-battery`(変更禁止)
- 更新時は `npm run build && npm run validate && npm run count-files` を studio-rizi ルートで実行してからpush
