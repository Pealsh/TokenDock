# TokenDock 使いやすさ改善と GitHub 公開 設計書

作成日: 2026-12-07
前提: `2026-12-06-tokendock-design.md` の機能はすべて完成済み

## 目的

- 初めて使う人が、迷わずに設定・ログイン・切断できる
- GitHub の Releases から zip をダウンロードしてすぐ使える（ソースからのインストールもできる）

## 対象外

- Gemini CLI・AI の自動認識・Cursor（保留）
- Homebrew 配布、Apple の公証（Developer ID）

## 1. 設定ウィンドウ

右クリックメニューの「設定…」（⌘,）で開く、普通のウィンドウ（SwiftUI `Settings` シーン）。タブは 3 つ。

| タブ | 中身 |
|---|---|
| 一般 | 配置（右/左/上/下）、外観、サイズ（スライダー 60〜160%）、常に表示/自動で隠す、ログイン時に起動、バージョン表示 |
| 表示 | ゲージごとの ON/OFF（実際の枠名で表示）、Claude Token / Codex Token の ON/OFF |
| アカウント | サービスごとの行（下記） |

右クリックメニューは短くする:

```
Claude  ● 接続済み
Codex   ○ 未ログイン
─────────
設定…            ⌘,
今すぐ更新
─────────
終了
```

（今のメニューにある配置・外観・サイズ・ゲージなどは設定ウィンドウへ移す）

## 2. アカウント（ログイン・切断・ログアウト）

サービスごとに 1 行:

```
Claude   ● 接続済み          [切断]
Codex    ○ 未ログイン        [ログイン]
```

- **ログイン**: 今と同じく `.command` ファイルでターミナルを開く（`claude auth login` / `codex login`）。押した後は行に「ログイン待ち…」とくるくるを出し、5 秒ごとに状態を確認する（最大 5 分）。つながったら「✓ 接続しました」を 3 秒出して「● 接続済み」へ。5 分たったら「ログインが確認できませんでした [もう一度]」
- **切断**: TokenDock がそのサービスを読まなくなるだけ。Claude Code / Codex のログインは変えない。設定 `disabledProviders` に保存し、そのサービスのリングと Token 枠をバーから外し、API とログの読み取りも止める。行は「切断中 [再接続]」
- **CLI からもログアウト…**: 行の右クリック（または「…」ボタン）から。確認ダイアログ「Claude Code からもログアウトします。ターミナルで使っている Claude Code も使えなくなります。よろしいですか？」→ OK でターミナルを開いて `claude auth logout` / `codex logout`
- 接続エラーの理由（HTTP 401 / 取得制限中など）は、状態の文字の下に小さく出す

## 3. 初回の案内

初めて起動したとき（設定 `didOnboard` が無いとき）だけ、小さな案内ウィンドウを出す。3 ページ:

1. **TokenDock とは**: 「Claude と Codex のプラン上限の残りを画面の端に表示します」＋バーの画像
2. **アカウント**: 見つかったサービスの状態とログインボタン（アカウントタブと同じ部品）
3. **キーチェーンの確認について**: 「次に出る確認では、ログインのパスワードを入れて『常に許可』を押してください。TokenDock はトークンを読むだけで、保存も外部への送信もしません」＋［Claude に接続］ボタン（押すと最初のキーチェーン読み取りをする）

最後に［始める］で閉じ、`didOnboard = true`。設定ウィンドウの一般タブに「案内をもう一度見る」を置く。

## 4. GitHub で公開する準備

### 署名と個人情報
- `project.yml` からチーム ID を外す。署名は `Config/Signing.xcconfig`（コミットする。既定は ad-hoc `CODE_SIGN_IDENTITY = -`）が `Config/Signing.local.xcconfig`（`.gitignore` 対象）を `#include?` で読み、持ち主だけがそこに自分のチーム ID を書く
- バンドル ID `com.pealsh.TokenDock` はそのまま（GitHub ユーザー名と同じため）

### 配布物
- `scripts/make-release.sh`: Release ビルド → `ditto -c -k --keepParent` で `dist/TokenDock-<version>.zip` と `.sha256` を作る
- `.github/workflows/release.yml`: `v*` のタグを push すると、macOS ランナーで xcodegen を入れてテスト → `make-release.sh` → GitHub Release を作って zip と sha256 を添付
- `scripts/install.sh`: ソースからビルドして `~/Applications/TokenDock.app` に入れて起動（Xcode と xcodegen が無ければ案内して終了）
- `scripts/uninstall.sh`: アプリを終了 → `~/Applications` と `/Applications` の TokenDock.app を削除 → 設定（`defaults delete com.pealsh.TokenDock`）を削除。キーチェーンや Claude Code / Codex の情報には触れない
- バージョン: `Info.plist` の `CFBundleShortVersionString` を `1.0.0`。設定の一般タブに表示

### README.md（日本語と英語）
- できること（バーの画像）、動作環境（macOS 26 以上）
- インストール（Releases の zip → アプリケーションフォルダ → 初回の「このまま開く」手順を画像付きで）／ソースから
- 使い方（ログイン、キーチェーンの「常に許可」、設定、ドラッグで移動）
- プライバシーとセキュリティ（トークンは読むだけ・メモリ上だけ・送信先は api.anthropic.com と chatgpt.com のみ）
- 注意（非公開 API を使っているため、提供元の変更で動かなくなることがある）
- アンインストール、ライセンス
- `LICENSE`: MIT（著作権者 Pealsh、2026）

### アイコン
- リング 3 本を重ねたシンプルなアイコンを Swift スクリプトで描いて `AppIcon.appiconset` を作る（スクリプトも残す）

## テスト

- 単体テスト: 切断（disabledProviders で読み取りが止まる・バーから外れる）、ログイン待ちの状態遷移（待ち → 接続 / タイムアウト）、初回案内フラグ、メニューの項目、`make-release.sh` の出力名
- 手動確認（ユーザー）: 初回案内、ログイン → 接続、切断 → 再接続、Releases の zip を別ユーザーか別の場所に入れて起動
