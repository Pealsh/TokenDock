# TokenDock — 開発の引き継ぎ（AI エージェント向け）

このファイルは、Claude / Codex / Gemini など、どの AI エージェントでも続きから開発できるようにするための引き継ぎ書です。作業を始める前に最後まで読んでください。`CLAUDE.md` と `GEMINI.md` はこのファイルを指しています。

## プロダクト

macOS の常駐アプリ。Claude Code と Codex CLI のプラン上限（5 時間枠・週枠など）の残りを、画面の端に密着した Liquid Glass のバーにリングで表示する。今月の使用トークン数も表示する。

- 対応 OS: macOS 26 以上（Liquid Glass / `NSGlassEffectView` を使うため）
- 言語: Swift 6 コンパイラ・Swift 5 言語モード、SwiftUI + AppKit、外部ライブラリなし
- プロジェクト生成: XcodeGen（`project.yml`）。`TokenDock.xcodeproj` はコミットしない

## 仕様と計画（必ず読む）

| 文書 | 内容 |
|---|---|
| `docs/superpowers/specs/2026-12-06-tokendock-design.md` | 本体の仕様（データ取得・表示・API・セキュリティ）。末尾に追加仕様が時系列で並ぶ |
| `docs/superpowers/specs/2026-12-07-tokendock-ux-release-design.md` | 使いやすさ改善と GitHub 公開の仕様（**今進めている作業**） |
| `docs/superpowers/plans/2026-12-07-tokendock-ux-release.md` | 上の仕様の実装計画（Task 1〜7） |
| `docs/superpowers/plans/2026-12-06-tokendock.md` | 本体の実装計画（完了済み） |

仕様が最優先。計画は仕様を実現する手順。食い違ったら仕様に従う。

## 進捗（最終更新: 2026-12-08）

使いやすさ改善と GitHub 公開の計画（`2026-12-07-tokendock-ux-release.md`）:

| Task | 内容 | 状態 |
|---|---|---|
| 1 | 設定の保存を減らす・ドラッグ判定・切断の土台 | 完了 |
| 2 | AccountsModel（ログイン待ち・切断・CLI ログアウト） | 完了 |
| 3 | 設定ウィンドウとメニューの整理 | 完了 |
| 4 | 初回の案内 | 完了 |
| 5 | 署名設定・インストール/リリース用スクリプト・バージョン 1.0.0 | 完了 |
| 6 | README（日英）・LICENSE（MIT）・アイコン・GitHub Actions リリース | 完了 |
| 7 | 全体レビュー | 完了 |

最新の状態は `git log --oneline` で確認すること。各タスクは 1 つ以上のコミットで完了している。

保留（ユーザー判断で今はやらない）: AI の自動認識、Gemini CLI 対応、Cursor 対応、Homebrew 配布、Apple の公証。

## ビルドとテスト

```bash
# テスト（必ず全部通すこと）
xcodegen generate >/dev/null && xcodebuild test -project TokenDock.xcodeproj -scheme TokenDock -destination 'platform=macOS' -quiet

# Release ビルドして起動（右端にバーが出る）
scripts/build-release.sh          # 最後に .app のパスを表示する
pkill -x TokenDock; open <表示されたパス>
```

テストはアプリをホストにして動く。アプリ側は環境変数 `XCTestConfigurationFilePath` があるとき何も起動しない。

## GitHub への公開

この作業ブランチ（`feat/tokendock`）の過去のコミットには、開発中に使っていた個人の Apple Developer Team ID が残っている。履歴ごと push すると公開されてしまうため、公開するときは以下の手順を踏む。

1. 未コミットの変更がないことを確認する
2. `scripts/make-public-branch.sh` を実行する。現在のツリーだけを `TokenDock 1.0.0` という 1 コミットにまとめた、履歴のない `public` ブランチをローカルに作る（push はしない。`public` ブランチが既にあれば何もせず中断する）
3. 内容を確認したら、**持ち主が自分で** `git push <remote> public:main` などを実行して GitHub へ公開する（このエージェントは実行しない）

## コードの地図

| 場所 | 役割 |
|---|---|
| `TokenDock/App/TokenDockApp.swift` | エントリ。AppDelegate（ObservableObject）が settings / store / accounts / パネルを作る。SwiftUI の `Settings` シーン |
| `TokenDock/Model/` | 純粋な型と計算（Gauge, GaugeLevel, ResetFormatter, WindowName, TokenCount, Provider, ConnectionState, APIReadResult など） |
| `TokenDock/Data/` | 取得: `ClaudeUsageAPIReader` / `CodexUsageAPIReader`（使用量 API）、`ClaudeLimitsReader` / `CodexLimitsReader`（ファイル・ログの予備手段）、`ClaudeMonthlyScanner` / `CodexMonthlyScanner`（今月のトークン、追記分だけ読む）、`APISession`（キャッシュ無し・リダイレクト拒否）、`CredentialCache`（メモリだけ） |
| `TokenDock/State/` | `AppSettings`（UserDefaults）、`UsageStore`（ポーリング・バックオフ・slot の合成）、`AccountsModel`（ログイン待ち・切断） |
| `TokenDock/UI/` | バー: `DockPanelController`（パネル）、`DockBarView`、`RingView`、`MonthTileView`、`BarGlassView`（Liquid Glass）、`DockLayout`（配置計算・純粋関数）、`AutoHideController`、`DetailPanelController`、`DockMenu` / `DockMenuController`、`VisibleSlots`、`DragTracker` |
| `TokenDock/UI/Settings/` | 設定ウィンドウ（一般・表示・アカウント） |
| `TokenDock/UI/Onboarding/` | 初回の案内 |
| `TokenDockTests/` | XCTest。ロジックはすべてここでテストする |
| `scripts/` | ビルド・statusline 連携用スクリプト |

## 守ること

1. **テストを先に書く**（失敗を確認 → 実装 → 成功）。ロジックは UI から切り離して純粋関数・注入可能な形にする
2. **トークンの扱い**: Claude はキーチェーン（`Claude Code-credentials`）、Codex は `~/.codex/auth.json` を**読むだけ**。書き込み・トークン更新・ログ出力・ファイル保存をしない。通信は `APISession`（ephemeral・キャッシュ無し）だけを使う。`URLSession.shared` は使わない
3. **使用量 API への問い合わせは控えめに**: Claude 5 分ごと、429 は指数バックオフ（最大 60 分）。テストで本物のネットワーク・キーチェーン・`~/.claude`・`~/.codex` に触れない
4. **スクリーンショット**: 画面全体や範囲指定で撮らない（ユーザーの別の画面が写る）。自分のウィンドウだけをウィンドウ ID で撮る: `CGWindowListCopyWindowInfo` で TokenDock のウィンドウ番号を取り、`screencapture -x -o -l <id> <file>`
5. **git**: ブランチ `feat/tokendock` で作業。**push しない**（ユーザーが自分でする）。コミットは小さく、日本語のメッセージ
6. UI は英語が初期設定。一般タブと初回案内で日本語に切り替えられる。UI 文言を追加するときは英語と日本語を用意する（Token 枠のラベルなど、共通表記は仕様に従う）
7. 個人情報（メールアドレス・Apple の Team ID）をコミットしない。署名の個人設定は `Config/Signing.local.xcconfig`（gitignore、Task 5 で導入）に置く

## 続きを始める手順

1. `git status` と `git log --oneline -10` で状態を確認（未コミットの変更があれば、何の途中か読み取ってから続ける）
2. 上の「進捗」で次のタスクを見つけ、計画ファイルの該当 Task を読む
3. テストを書いて実装し、全テストを通してコミット
4. このファイルの「進捗」表を更新してコミット
