# Save battery 開発・公開計画書

**バージョン:** 1.0
**作成日:** 2026-09-20
**対象OS:** macOS 26.4以降(macOS 27 Golden Gate 正式対応)
**対象ハードウェア:** Apple Silicon Mac(内蔵バッテリー搭載機)
**開発言語:** Swift 6 / AppKit(Swift Package Manager ビルド)
**ライセンス:** MIT(本プロジェクトは新規実装であり、mhaeuser/Battery-Toolkit の設計思想を参考にした Community Fork 位置づけ)

---

## 1. エグゼクティブサマリー

上流 mhaeuser/Battery-Toolkit v1.8 は2026年3月にアーカイブされ、macOS 27対応版は存在しない。
macOS 26.7/27 では従来のSMC直接充電制御(CH0B/CH0C/bfF0 系キー)および AppleSmartBattery への
書き込みが root 権限でも `kIOReturnNotPrivileged (0xe00002c1)` で拒否されることが報告されており、
Apple の新しい SOC-limit 機構は `com.apple.private.iokit.soc-limit` という private entitlement で
保護されている。

**本プロジェクトでは private entitlement に依存しない**ことを設計原則とする。

実機検証(macOS 27.0 / M1 Max)の結果:

| 検証項目 | 結果 |
| --- | --- |
| `pmset -g battlimit`(読み取り) | ✅ 公開CLIで動作 |
| `pmset battlimit N`(書き込み) | ❌ CLIにセッターが存在しない(usage エラー) |
| Shortcuts「バッテリー充電上限を設定」アクション | ✅ macOS 26.4+ で利用可能(Apple署名が権限保持) |
| Appleネイティブ充電上限(80〜100%) | ✅ macOS 26.4+ で利用可能 |

したがって、本プロジェクトは計画書の Backend 分離型設計に基づき、
**特権daemonを持たない単一プロセスの軽量メニューバーアプリ**として実装する。

## 2. 設計目標(ユーザー要件)

1. **バックグラウンド常駐・メニューバー動作**: `LSUIElement=true` + `NSApplication.setActivationPolicy(.accessory)` でドック非表示
2. **軽量**: 特権daemon・常駐ワーカーなし。IOKit電源イベント通知はイベント駆動、フォールバックポーリングは60秒間隔のみ
3. **クラッシュ安全性・メモリ安全性・安定性**: force unwrap 禁止、Result型によるエラー伝播、バックエンド呼び出しはタイムアウト付き非同期、OSアップデートで機能が失われても Read-only モードへ自動降格(アプリ自体は壊れない)
4. **日本語・英語完全対応**: すべてのUI文言を `Localizable.strings`(ja/en)で管理

## 3. アーキテクチャ

```text
Save battery.app(単一プロセス・特権なし)
├── AppDelegate(メニューバー常駐制御)
├── PowerMonitor
│     IOPSCopyPowerSourcesInfo / IOKit通知(イベント駆動)
│     → BatteryStatus(残量・充電中・AC接続・健全性)
├── ChargeLimitBackend(protocol)
│     ├── ShortcutsChargeLimitBackend(主経路)
│     │     `shortcuts run <name>` + stdin で上限%を渡す
│     │     Appleの「バッテリー充電上限を設定」アクションが権限を持つ
│     └── ReadOnlyBackend(フォールバック・監視のみ)
├── BackendSelector
│     OSバージョン + capability probe の実行結果で決定
│     (OS番号だけでは決めない — 計画書 §16 方針)
├── DiagnosticsView(診断ウィンドウ・コピー機能付き)
└── Localization(ja/en Localizable.strings)
```

### Backend選択ロジック

```text
if nativeChargeLimitShortcutsAvailable {   // shortcuts list で検出
    ShortcutsChargeLimitBackend
} else {
    ReadOnlyBackend   // 機能が使えなくてもアプリは必ず起動・監視を続ける
}
```

macOS 26.4未満は `LSMinimumSystemVersion` でインストール不可とし、
旧OSユーザーには上流 Battery Toolkit を案内する(README記載)。
従来型SMC直接制御はmacOS 26.7/27では動作しないため実装しない(計画書 §5, §30 に整合)。

## 4. 主要機能

| 機能 | 実装 |
| --- | --- |
| メニューバー残量表示 | SF Symbols バッテリーアイコン + % |
| 充電上限設定 | 80/85/90/95/100%(ネイティブ上限仕様に一致) |
| 今すぐ100%まで充電 | 上限を一時的に100%へ設定 |
| バッテリー状態監視 | 残量・充電状態・AC接続・バッテリー健全性情報 |
| 診断ウィンドウ | Backend・OS・チップ・capability一覧・クリップボードコピー |
| ログイン時自動起動 | SMAppService.mainApp |
| Read-only フォールバック | バックエンド利用不可時も監視・表示は継続 |

## 5. 安全設計

- **クラッシュ安全性**: `try?`/Result型でエラーを吸収し、UIは常に状態を表示。プロセス起動時の `fatalError` なし
- **メモリ安全性**: Swift ARC + 循環参照回避(`[weak self]`)。監視は IOKit runloop source のイベント駆動
- **プロセス実行の安全策**: `Process` は引数配列使用(シェル文字列展開なし)、標準入力で値を渡し、タイムアウトとエラー収集を実装
- **充電の安全フェイル**: 本アプリはOSのネイティブ機構に設定を委譲するのみで、充電断/再開の制御はOS側が行う。アプリ終了・クラッシュ時もOSが上限設定を維持するため過充電リスクを構造的に排除
- **private API 不使用**: 公開API(IOPS / IOKit読み取り / shortcuts CLI / SMAppService)のみ

## 6. テスト計画

| 項目 | 方法 |
| --- | --- |
| ユニットテスト | `swift test`(状態遷移・Backend選択・フォーマット) |
| ビルド | `swift build -c release`(SDK 26.4 / arm64) |
| 実機動作 | macOS 27.0(M1 Max)で起動・メニュー表示・診断表示を確認 |
| Backend probe | 実機の shortcuts 状態で Shortcuts/ReadOnly 両分岐を確認 |
| メモリ・CPU | Activity Monitor 目視 + ポーリング間隔設計で確認 |

実機での実際の充電上限変更(Shortcuts連携のE2E)はユーザー環境でショートカットを
作成後に行うため、アプリには probe 結果を表示する診断画面と、ショートカット未作成時の
セットアップガイドを実装する。

## 7. 公開計画

1. **GitHub**: `oriyu90/save-battery`(公開)/ main ブランチ / v1.0.0 タグ
2. **Release**: ad-hoc署名(`codesign --sign -`)のDMGを添付。未公証である旨を明記
3. **README**: Author Yuki_Orita / MITライセンス / 上流プロジェクトへの謝辞と相違点
4. **保守メモ**: `save-battery.md`(リポジトリ直下、公開物に出さない事項)
5. **紹介サイト**: `oriyu90/studio-rizi` の `website/projects/save-battery/` に
   日英中葡4言語で作成し、`npm run build && npm run validate && npm run count-files` を通す
6. **Cloudflare Pages**: `studio-rizi` の main push で自動デプロイ

## 8. リリース後のロードマップ(保守メモに記載)

- 2.1: 電源アダプタ制御(CHIE 書き込みが実機で検証できた場合)
- 2.2: Appleが公開APIを追加した際の Backend 差し替え(設計済み Adapter 構造で対応)
