# TokenDock 使いやすさ改善と GitHub 公開 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 設定ウィンドウ・アカウント管理（ログイン待ち・切断・CLI ログアウト）・初回案内を加え、GitHub Releases の zip とソースから入れられる形にする。

**Architecture:** 状態とロジック（AccountsModel・DragTracker・設定）は UI から切り離してテストする。設定ウィンドウと初回案内は SwiftUI、表示は既存の AppKit パネルのまま。配布はシェルスクリプトと GitHub Actions。

**Tech Stack:** Swift 6.4 (Swift 5 mode) / SwiftUI / AppKit / XCTest / XcodeGen / bash / GitHub Actions

**Spec:** `docs/superpowers/specs/2026-12-07-tokendock-ux-release-design.md`（前提: `docs/superpowers/specs/2026-12-06-tokendock-design.md`）

## Global Constraints

- macOS 26 以上、外部ライブラリなし、UI 文言は日本語（README は日本語と英語）
- トークンは読むだけ・メモリ上だけ・ログに出さない。キーチェーン・`~/.claude`・`~/.codex` に書き込まない
- ターミナル起動は既存の `.command` 方式（AppleScript 禁止）
- バーの見た目・挙動（Liquid Glass、密着、ドラッグ、自動で隠す、サイズ）は変えない
- テスト: `xcodegen generate >/dev/null && xcodebuild test -project TokenDock.xcodeproj -scheme TokenDock -destination 'platform=macOS' -quiet`（リポジトリのルートで実行。以下 `TEST`）
- 動作確認のスクリーンショットはバー/ウィンドウの範囲だけ（`screencapture -R`）、関係ない内容が写ったら削除
- コミット末尾 `Co-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>`、push しない

## Review Focus

1. **切断中のサービスが裏で通信し続ける** — 切断したら API もログも読まない。Task 1 でテスト。
2. **ログイン待ちのポーリングが API 制限を踏む** — 待ち中の確認は「認証情報があるか」をローカルで見るだけにし、API は接続を確かめる 1 回だけ。Task 2 でテスト。
3. **設定ウィンドウが LSUIElement アプリで前面に来ない** — 開くときに `NSApp.activate()`。Task 3 で手動確認。
4. **他人の環境でビルドが署名エラーになる** — 既定は ad-hoc。`Signing.local.xcconfig` が無くても通る。Task 5 で確認。
5. **Releases の zip が壊れる/権限が落ちる** — `ditto -c -k --keepParent` を使い、展開して起動できるかを確認。Task 5 で確認。

---

### Task 1: 設定の保存を減らす・ドラッグ判定・切断

**Files:**
- Modify: `TokenDock/State/AppSettings.swift`, `TokenDock/State/UsageStore.swift`, `TokenDock/UI/ContextMenuHostingView.swift`, `TokenDock/UI/DockBarView.swift`, `TokenDock/UI/DockMenu.swift`（ゲージ表示が切断中サービスを出さない）
- Create: `TokenDock/UI/DragTracker.swift`
- Test: `TokenDockTests/AppSettingsTests.swift`, `TokenDockTests/DragTrackerTests.swift`, `TokenDockTests/UsageStoreTests.swift`

**Interfaces:**
- Produces:
  ```swift
  // AppSettings
  @Published var disabledProviders: Set<Provider>   // key "disabledProviders", 初期 []
  // scale / offset: 値が変わったときだけ UserDefaults に書く。範囲外は1回の代入で丸める（didSet の再入をしない）
  struct DragTracker { init(threshold: CGFloat = 4); mutating func begin(at: CGPoint)
                       mutating func move(to: CGPoint) -> Bool   // しきい値を超えたら以後 true
                       var isDragging: Bool { get } }
  // UsageStore: 切断中のサービスは API・ログ・月次スキャンを呼ばず、そのゲージと Token の slot を消す
  func setDisabledProviders(_ p: Set<Provider>)
  ```
- [ ] 失敗するテスト: scale を同じ値で 10 回代入 → UserDefaults への書き込みは 1 回（書き込み回数を数える UserDefaults サブクラスを注入）/ scale 2.0 → 1.6 で `objectWillChange` 1 回 / DragTracker 3pt で false・5pt で true・以後 true / Claude を切断 → readClaudeAPI・readClaude・scanMonthly が呼ばれない、claude5h・claudeWeek・Claude Token の slot が無い / 再接続 → 次の poll で取得
- [ ] `TEST` で失敗を確認 → 実装 → `TEST` で成功
- [ ] ContextMenuHostingView のしきい値判定を DragTracker に置き換える
- [ ] Commit `fix: 設定の書き込みを減らし、ドラッグ判定と切断を追加`

### Task 2: AccountsModel（ログイン待ち・切断・CLI ログアウト）

**Files:**
- Create: `TokenDock/State/AccountsModel.swift`
- Modify: `TokenDock/UI/LoginLauncher.swift`（ログアウト用コマンドを追加）
- Test: `TokenDockTests/AccountsModelTests.swift`, `TokenDockTests/LoginLauncherTests.swift`

**Interfaces:**
- Consumes: `UsageStore`（接続状態・`retryClaudeNow`・codex の再取得）、`AppSettings.disabledProviders`、`LoginLauncher`
- Produces:
  ```swift
  enum AccountPhase: Equatable { case idle, waitingForLogin(since: Date), justConnected, loginTimedOut }
  @MainActor final class AccountsModel: ObservableObject {
    init(store: UsageStore, settings: AppSettings, launcher: LoginLauncher,
         hasCredentials: @escaping (Provider) -> Bool,   // ローカルの認証情報の有無だけ（API を叩かない）
         clock: @escaping () -> Date = Date.init, tickInterval: TimeInterval = 5)
    @Published private(set) var phase: [Provider: AccountPhase]
    func status(for: Provider) -> ConnectionState         // 切断中は専用表示に使う
    func isDisabled(_ p: Provider) -> Bool
    func login(_ p: Provider)        // launcher で `claude auth login` / `codex login`、phase = waiting
    func disconnect(_ p: Provider)   // disabledProviders に追加
    func reconnect(_ p: Provider)    // 外す＋すぐ再取得
    func logoutCLI(_ p: Provider)    // launcher で `claude auth logout` / `codex logout`、その後 disconnect しない（状態は次の取得で未ログインになる）
  }
  // LoginLauncher: enum LauncherCommand { case login(Provider), logout(Provider) } に一般化
  ```
- [ ] 失敗するテスト: login → waiting。5 秒ごとの tick で hasCredentials が false のあいだは API を呼ばない。true になったら 1 回だけ再取得 → 接続済みなら justConnected → 3 秒後 idle / 5 分で loginTimedOut / disconnect・reconnect が settings と store に反映 / logout コマンドのファイル内容（`#!/bin/zsh -l\nclaude auth logout\n` など、0700）
- [ ] `TEST` 失敗 → 実装 → 成功
- [ ] Commit `feat: アカウント管理（ログイン待ち・切断・ログアウト）`

### Task 3: 設定ウィンドウとメニューの整理

**Files:**
- Create: `TokenDock/UI/Settings/SettingsView.swift`, `GeneralTab.swift`, `DisplayTab.swift`, `AccountsTab.swift`, `AccountRow.swift`
- Modify: `TokenDock/App/TokenDockApp.swift`（`Settings` シーンに SettingsView、environmentObject で settings/store/accounts を渡す。AppDelegate で生成）、`TokenDock/UI/DockMenu.swift`、`DockMenuController.swift`
- Test: `TokenDockTests/DockMenuTests.swift`

**Interfaces:**
- メニュー項目（この順）: 接続状態 2 行 → 区切り → `設定…`（⌘,、`NSApp.activate()` してから `NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)`）→ `今すぐ更新`（両方の API を待ち時間を守って取得）→ 区切り → `終了`
- 一般タブ: 配置 Picker、外観 Picker、サイズ Slider(0.6…1.6, step 0.05, % 表示)、常に表示/自動で隠す Toggle、ログイン時に起動 Toggle、`案内をもう一度見る` ボタン、バージョン（`CFBundleShortVersionString`）
- 表示タブ: ゲージごとの Toggle（実際の枠名、データが無ければ汎用名）、Claude Token / Codex Token Toggle
- アカウントタブ: AccountRow ×2 — 状態（色付きの丸＋文言、エラー理由は下に小さく）、ボタン（未ログイン → `ログイン`、待ち → ProgressView＋`ログイン待ち…`、接続済み → `切断`、切断中 → `再接続`、タイムアウト → `ログインが確認できませんでした` ＋ `もう一度`）、`…` メニューに `CLI からもログアウト…`（確認 alert の文言は spec のとおり）
- [ ] 失敗するテスト: DockMenu の項目タイトルと順序、`設定…` のキー ⌘,
- [ ] 実装 → `TEST` 成功
- [ ] Release ビルドで起動し、設定ウィンドウを開いてウィンドウ範囲だけ撮影（3 タブ）。前面に来ることを確認
- [ ] Commit `feat: 設定ウィンドウとメニューの整理`

### Task 4: 初回の案内

**Files:**
- Create: `TokenDock/UI/Onboarding/OnboardingView.swift`, `TokenDock/UI/Onboarding/OnboardingWindowController.swift`
- Modify: `TokenDock/State/AppSettings.swift`（`didOnboard` key "didOnboard"、初期 false）、`TokenDock/App/TokenDockApp.swift`、`GeneralTab.swift`
- Test: `TokenDockTests/AppSettingsTests.swift`, `TokenDockTests/OnboardingTests.swift`

**Interfaces:**
- 3 ページ（spec の文言どおり）。2 ページ目は AccountRow を再利用。3 ページ目の `Claude に接続` は `store.retryClaudeNow()`。最後の `始める` で `didOnboard = true` して閉じる
- 起動時 `didOnboard == false` なら表示（`NSApp.activate()`）。`案内をもう一度見る` で再表示
- 既存ユーザー（`scale`/`edge` などの設定が既にある）は `didOnboard = true` として扱い、案内を出さない
- [ ] 失敗するテスト: 新規 → 表示する、既存設定あり → 表示しない、`始める` で保存
- [ ] 実装 → `TEST` 成功 → `defaults delete com.pealsh.TokenDock didOnboard` 相当の新規状態で起動して 3 ページを撮影（ウィンドウ範囲のみ）
- [ ] Commit `feat: 初回の案内`

### Task 5: 署名設定・スクリプト・バージョン

**Files:**
- Create: `Config/Signing.xcconfig`（`CODE_SIGN_IDENTITY = -`、`CODE_SIGN_STYLE = Manual`、`DEVELOPMENT_TEAM =`、最後に `#include? "Signing.local.xcconfig"`）、`Config/Signing.local.xcconfig`（**gitignore**。持ち主用に `CODE_SIGN_STYLE = Automatic`、`CODE_SIGN_IDENTITY = Apple Development`、`DEVELOPMENT_TEAM = <YOUR_TEAM_ID>`）、`scripts/make-release.sh`、`scripts/install.sh`、`scripts/uninstall.sh`
- Modify: `project.yml`（アプリ target の署名系設定を削除し `configFiles` で `Config/Signing.xcconfig` を指定）、`TokenDock/App/Info.plist`（`CFBundleShortVersionString` 1.0.0、`CFBundleVersion` 1）、`.gitignore`（`Config/Signing.local.xcconfig`、`dist/`、`build-release/`）、`scripts/build-release.sh`（make-release から使う形に整理）
- [ ] `make-release.sh`: Release ビルド → `dist/TokenDock-<version>.zip`（`ditto -c -k --keepParent`）と `.sha256`。version は Info.plist から読む
- [ ] `install.sh`: xcode-select と xcodegen を確認（無ければ導入方法を表示して終了）→ ビルド → `~/Applications/TokenDock.app` に置き換え → 起動
- [ ] `uninstall.sh`: 終了 → `~/Applications` と `/Applications` の TokenDock.app を削除（存在確認してから）→ `defaults delete com.pealsh.TokenDock`。キーチェーンや `~/.claude`・`~/.codex` には触れない。実行前に何を消すか表示して `y/N` 確認
- [ ] 確認: `Signing.local.xcconfig` を一時的に退避した状態でビルドが ad-hoc で通る → 戻すとチーム署名になる（`codesign -dv`）。`make-release.sh` の zip を `/tmp` 以外の scratchpad に展開して起動できる。`install.sh` はスクラッチ先のパスを引数で指定できるようにしてそこで試す（本物の `~/Applications` は触らない）。`uninstall.sh` は実行しない（`bash -n` と shellcheck があれば構文確認のみ）
- [ ] `TEST` 成功 → Commit `build: 署名設定の分離とインストール・リリース用スクリプト`

### Task 6: README・LICENSE・アイコン・リリース自動化

**Files:**
- Create: `README.md`（日本語 → English の順。spec の目次どおり。スクリーンショットは `docs/images/` に置く: バー右配置・設定ウィンドウ 3 タブ・初回案内。Task 3/4 の撮影画像を使う）、`LICENSE`（MIT, Copyright (c) 2026 Pealsh）、`scripts/make-icon.swift`（リング 3 本のアイコンを AppKit で描き、`TokenDock/Assets.xcassets/AppIcon.appiconset` の全サイズ PNG と Contents.json を出力）、`TokenDock/Assets.xcassets`、`.github/workflows/release.yml`
- Modify: `project.yml`（アセットを含める、`ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`）
- [x] release.yml: `on: push: tags: ['v*']`、`runs-on: macos-26`（無ければ `macos-latest` を使い、Xcode 26 を `xcodes`/`sudo xcode-select` で選ぶ手順をコメントで残す）、`brew install xcodegen` → `TEST` → `scripts/make-release.sh` → `gh release create "$GITHUB_REF_NAME" dist/*.zip dist/*.sha256 --generate-notes`（`GH_TOKEN: ${{ github.token }}`、`permissions: contents: write`）
- [x] README の Gatekeeper 手順（macOS 26）: zip を展開 → アプリケーションへ → 開く → 止められたら システム設定 › プライバシーとセキュリティ › 「このまま開く」。キーチェーンの「常に許可」の説明。非公開 API の注意。プライバシー（読むだけ・メモリ上だけ・送信先 2 つ）。アンインストール
- [x] README・LICENSE・ワークフローを含む追跡ファイル全体に個人のメールアドレスや実際の Team ID が入っていないことを `git grep` で確認する（0 件。`Config/Signing.local.xcconfig` は untracked なので除外対象）
- [x] アイコン生成 → ビルドしてアイコンが付くことを確認 → `TEST` 成功
- [x] Commit `docs: README・LICENSE・アイコン・リリース自動化`

### Task 7: 全体レビュー（Opus）

- 範囲 `c26921b..HEAD`。セキュリティ（トークン・ログアウト確認・スクリプトの削除範囲）、Review Focus 5 項目、公開リポジトリに出る情報を重点に

- [x] 現行ツリーをレビュー。初回案内前の Claude API 取得を止め、切断した枠が再読込で戻る問題と、手動更新が取得間隔を飛ばす問題を修正した。
- [x] 配布 ZIP のチェックサム、署名、アイコン、Apple Silicon と Intel 向けバイナリを確認した。アンインストールは一時ディレクトリで dry-run を確認した。
- 実アカウントでのログイン・切断・再接続と GitHub Actions 上の公開は、公開時の手動確認として残す。
