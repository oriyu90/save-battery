# Save battery

**Save battery** は macOS 27 (Golden Gate) / macOS 26.4+ 向けの軽量メニューバー常駐型バッテリー管理ユーティリティです。バッテリー状態の監視と、macOSネイティブの充電上限(Charge Limit)の制御を、特権を持たない単一プロセスで提供します。

A lightweight, menu-bar resident battery utility for macOS 27 (Golden Gate) / macOS 26.4+. It monitors battery state and drives Apple's native charge limit — in a single unprivileged process.

- **Author / 著作者:** Yuki_Orita ([Studio RIZI](https://studio-rizi.pages.dev/))
- **License:** MIT
- **紹介サイト / Website:** https://studio-rizi.pages.dev/projects/save-battery/
- **Issues:** [GitHub Issues](https://github.com/oriyu90/save-battery/issues)

---

## 背景 / Background

このプロジェクトは [mhaeuser/Battery-Toolkit](https://github.com/mhaeuser/Battery-Toolkit)(BSD-3-Clause)の設計思想 — メニューバー常駐・軽量・安全性最優先 — を参考にした Community Fork 位置づけの新規実装です。

This project is a new implementation inspired by the design of [mhaeuser/Battery-Toolkit](https://github.com/mhaeuser/Battery-Toolkit) (BSD-3-Clause): menu-bar resident, lightweight, and safety-first.

macOS 26.7 / 27 では、旧Battery Toolkitが使っていたSMC直接充電制御(`CH0B`/`CH0C`/`bfF0`系キー)や `AppleSmartBattery` への書き込みが root 権限でも拒否されるようになりました。Appleは代わりに macOS 26.4+ でネイティブ充電上限(80〜100%)を提供しています。

On macOS 26.7 / 27, the low-level SMC charging-control path used by older tools is rejected by the OS even for root. Apple instead ships a native charge limit (80–100%) on macOS 26.4+.

**Save battery はこのネイティブ機構を公式経路(Shortcuts)経由で利用します。private entitlement も特権daemonも使いません。**

**Save battery drives that native mechanism through the official path (Shortcuts). No private entitlements, no privileged daemon.**

## 動作環境 / Requirements

| 項目 | 要件 |
| --- | --- |
| OS | macOS 26.4 以降(macOS 27 正式対応 / macOS 26.4+; macOS 27 fully supported) |
| ハードウェア | Apple Silicon Mac(内蔵バッテリー搭載機) |
| 充電上限の制御 | macOS 26.4+ のショートカットアクション「バッテリー充電上限を設定」(Set Battery Charge Limit) |

## 機能 / Features

- メニューバーへのバッテリー残量・充電状態の常時表示(イベント駆動・軽量)
- 充電上限の設定: 80 / 85 / 90 / 95 / 100%(Appleネイティブ仕様に準拠)
- 「今すぐ100%まで充電」
- バッテリー健全性(サイクル数・最大容量)の表示
- 診断ウィンドウ(ワンクリックでクリップボードにコピー可能)
- ログイン時起動(SMAppService)
- 日本語 / 英語 完全対応 UI

## 設計 / Design

```text
Save battery.app(単一プロセス・非特権・ドック非表示)
├── PowerMonitor        … IOPS/IOKit のイベント駆動監視(フォールバック60秒)
├── ChargeLimitBackend  … 制御の抽象化レイヤー
│    ├── ShortcutsChargeLimitBackend … Apple純正アクションを `shortcuts` CLI で駆動
│    └── ReadOnlyBackend             … 利用不可時の読み取り専用フォールバック
└── BackendSelector     … OSバージョン + 実_capability probe_ でバックエンドを決定
```

安全性 / Safety:

- **クラッシュ安全性**: force unwrap を排除し、すべての外部処理はタイムアウト付き・エラーはResult型で伝播。機能が使えないOSではアプリが壊れるのではなく Read-only モードへ自動降格します
- **メモリ安全性**: ARC + `weak` 参照、IOKitコールバックのcontext管理、循環参照なし
- **充電の安全フェイル**: 充電のON/OFF制御は一切アプリが持たず、OSネイティブ機構に上限設定のみを委譲。アプリがクラッシュ・終了してもMacはApple標準の充電管理下にあります
- **軽量性**: 常駐1プロセス・実測RSS約68MB・CPU ほぼ0%・スレッド4本

## セットアップ / Setup

1. [Releases](https://github.com/oriyu90/save-battery/releases) から最新のDMGをダウンロードし、`Save battery.app` をアプリケーションフォルダへドラッグします
2. アプリを起動します(初回はシステム設定 → プライバシーとセキュリティで許可が必要です — 詳細は下記)
3. メニューバーの「セットアップガイド…」に従い、ショートカットアプリで「Save Battery」ショートカットを作成します:
   - アクション「バッテリー充電上限を設定」(Set Battery Charge Limit)を追加
   - 詳細(i)画面で「入力を受け取る: テキスト」を有効化
   - アクションの「充電上限」パラメータに「ショートカット入力」変数を挿入
   - 変数挿入が動かない場合は「もし」5分岐(80/85/90/95/100)の固定値構成でも動作します
4. メニューから希望の充電上限(例: 80%)を選択します

### 初回起動時の Gatekeeper 警告 / First-launch Gatekeeper warning

本アプリは **ad-hoc署名かつ未公証** です(Developer ID署名・公証は行っていません)。初回起動時にmacOSが開始をブロックした場合は、**システム設定 → プライバシーとセキュリティ** で「このまま許可」を選択してください。

The app is **ad-hoc signed and not notarized**. If macOS blocks the first launch, allow it under **System Settings → Privacy & Security**.

## 開発 / Development

```bash
# ビルド / build
swift build

# テスト / tests (17 cases)
swift test        # Xcode toolchain: DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test

# .app バンドル + ad-hoc署名 / app bundle + ad-hoc signing
scripts/build-app.sh

# DMG付きビルド / build with DMG
BUILD_DMG=1 scripts/build-app.sh

# CLI診断レポート / CLI diagnostics report
dist/"Save battery.app/Contents/MacOS/Save battery" --print-diagnostics
```

## 制限 / Limitations

- macOS 26.7 / 27 では従来型のSMC直接充電ON/OFF、MagSafe LED制御、`AppleSmartBattery` 直接書き込みはOS側で拒否されるため実装していません(計画の詳細は `PLAN.md`)
- 充電上限の変更はショートカット経由のため、初回のみショートカットの作成が必要です
- Intel Mac には対応していません

## 謝辞 / Acknowledgements

- [mhaeuser/Battery-Toolkit](https://github.com/mhaeuser/Battery-Toolkit) by Marvin Häuser (BSD-3-Clause) — 設計思想とアーキテクチャの参考にしました
- Battery charge limiting itself is performed entirely by Apple's native macOS mechanism

## License

MIT License — see [LICENSE](LICENSE).
