<p align="center">
  <img src="TokenDock/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width="128" alt="TokenDock icon">
</p>

<h1 align="center">TokenDock</h1>

<p align="center">
  <strong>ドパドパ進めたいバイブコーダーへ。</strong><br>
  Claude Code と Codex CLI の残り使用枠と、今月使ったトークン数を画面の端に。<br>
  プロンプトを流したら、YouTube や X を見たり、ネットサーフィンしたりしながらチラ見。<br>
  使用量を確認するために、別タブやアプリを開く手間はありません。
</p>

<p align="center">
  <a href="https://github.com/Pealsh/TokenDock/releases/download/v1.0.1/TokenDock-1.0.1.zip"><strong>macOS アプリをダウンロード / Download for macOS</strong></a>
  <br>v1.0.1 · macOS 26 以上 / macOS 26 or later
</p>

---

## 日本語

### できること

- 画面の端（上下左右から選べる）に密着した Liquid Glass のバーに、Claude / Codex の各プラン枠（5 時間枠・週枠など）の残りをリングで表示
- 今月使ったトークン数も表示
- ドラッグで位置を調整、バーの大きさや表示項目を設定で変更

<p align="center">
  <img src="docs/images/bar_right.png" width="68" alt="画面右端のバー（サンプルデータ）">
</p>

### 動作環境

- macOS 26 以上（Liquid Glass の `NSGlassEffectView` を使うため）

### インストール

1. [TokenDock-1.0.1.zip](https://github.com/Pealsh/TokenDock/releases/download/v1.0.1/TokenDock-1.0.1.zip) をダウンロードして、ダブルクリックで展開する
2. `TokenDock.app` を「アプリケーション」フォルダへドラッグする
3. 初回起動時、未署名アプリとして止められることがある（macOS 26 の Gatekeeper）。その場合:
   - いったん閉じて、**システム設定 › プライバシーとセキュリティ** を開く
   - 「セキュリティ」までスクロールし、TokenDock の **「このまま開く」** を選ぶ
   - 確認ダイアログの案内に従って開く

配布物は ad-hoc 署名で、Apple の公証を受けていません。画面の例は [Apple の Gatekeeper ガイド](https://support.apple.com/ja-jp/102445) を参照してください。

ほかのバージョンは [Releases](https://github.com/Pealsh/TokenDock/releases) にあります。

<details>
<summary>開発者向け：ソースからビルド</summary>

Xcode 26 以上と [XcodeGen](https://github.com/yonaskolb/XcodeGen) を用意し、ソースのルートで実行します。

```bash
scripts/install.sh
```

`~/Applications/TokenDock.app` にインストールされ、起動する。インストール先を変えたい場合は `scripts/install.sh --prefix <dir>` を使う。

</details>

### 使い方

- アプリの表示言語は初期状態で英語です。**Settings… → General → Language** で **日本語** に切り替えられます。初回案内の最初のページでも選べます。
- 起動すると初回の案内が出る。Claude・Codex へのログイン状態を確認し、必要ならログインする
- ログイン確認でキーチェーンのダイアログが出たら、ログインパスワードを入れて **「常に許可」** を押す（毎回聞かれるのを防ぐため）
- バーを右クリックすると設定を開ける（メニューバーアイコンはない）。Finder や Spotlight から起動中の TokenDock をもう一度開いても設定が開く
  - **一般**: バーの配置（上下左右）・外観・サイズ・常時表示/自動で隠す・ログイン時起動
  - **表示**: バーに出す項目（Claude 5h / Week、Codex 30d / 副枠、各 Token）
  - **アカウント**: 接続状態の確認・切断・ログアウト
- バーは直接ドラッグして位置を変えられる

<p align="center">
  <img src="docs/images/settings_general.png" width="260" alt="設定: 一般">
  <img src="docs/images/settings_display.png" width="260" alt="設定: 表示">
  <img src="docs/images/settings_accounts.png" width="260" alt="設定: アカウント">
</p>

[初回案内](docs/images/onboarding_1.png) · [アカウントの確認](docs/images/onboarding_2.png) · [キーチェーンの説明](docs/images/onboarding_3.png)

### プライバシーとセキュリティ

- Claude の認証情報はキーチェーン（`Claude Code-credentials`）、Codex は `~/.codex/auth.json` から**読むだけ**。書き込み・トークンの更新・保存はしない
- 読み取った情報はメモリ上だけで扱い、ディスクへの保存やログ出力はしない
- 通信先は `api.anthropic.com` と `chatgpt.com` のみ。それ以外への送信はない
- 利用状況の収集・送信（テレメトリ）は一切行わない

### 注意（非公開 API について）

TokenDock は Claude Code / Codex CLI の内部的な使用量 API を利用している。これは公式に公開されたインターフェースではないため、提供元の仕様変更によって予告なく動かなくなる可能性がある。

### アンインストール

```bash
scripts/uninstall.sh
```

アプリを終了し、`~/Applications` と `/Applications` の `TokenDock.app`、アプリの設定（`defaults delete com.pealsh.TokenDock`）を削除する。キーチェーンや `~/.claude`、`~/.codex` の中身には触れない。

### ライセンス

[MIT License](LICENSE)

### 開発者向け: リポジトリの公開

この作業ブランチの履歴には、開発中に使っていた個人の Apple Developer Team ID が過去のコミットに残っている。そのため GitHub へ公開するときは、履歴ごと push せず、`scripts/make-public-branch.sh` で現在のツリーだけを 1 コミットにまとめた `public` ブランチをローカルに作り、それを持ち主が自分で push する。

```bash
scripts/make-public-branch.sh   # ローカルに public ブランチを作る（push はしない）
git push origin public:main     # 持ち主が自分の判断で実行する
```

---

## English

### Features

Send a prompt, then watch YouTube, scroll X, or browse the web. You can glance at your remaining Claude Code and Codex CLI quota and this month’s token usage at the edge of your screen without switching tabs or opening another app.

- Shows the remaining plan quota for Claude Code and Codex CLI (5-hour window, weekly window, etc.) as rings on a Liquid Glass bar docked to an edge of the screen (top, bottom, left, or right)
- Shows tokens used so far this month
- Drag to reposition the bar; adjust size and visible items in Settings

<p align="center">
  <img src="docs/images/bar_right.png" width="68" alt="Right-edge bar with sample data">
</p>

### Requirements

- macOS 26 or later (uses Liquid Glass's `NSGlassEffectView`)

### Install

1. Download [TokenDock-1.0.1.zip](https://github.com/Pealsh/TokenDock/releases/download/v1.0.1/TokenDock-1.0.1.zip) and double-click it to unzip
2. Drag `TokenDock.app` into your Applications folder
3. On first launch, macOS 26's Gatekeeper may block it as an unsigned app. If so:
   - Close the dialog and open **System Settings › Privacy & Security**
   - Scroll to Security and click **"Open Anyway"** for TokenDock
   - Follow the confirmation prompt to open the app

The release build uses ad-hoc signing and is not notarized. See the screenshot in [Apple's Gatekeeper guide](https://support.apple.com/en-us/102445).

See [Releases](https://github.com/Pealsh/TokenDock/releases) for other versions.

<details>
<summary>For developers: build from source</summary>

With Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) installed, run this from the source directory:

```bash
scripts/install.sh
```

This installs to `~/Applications/TokenDock.app` and launches it. Use `scripts/install.sh --prefix <dir>` to install elsewhere.

</details>

### Usage

- The app starts in English. Choose **日本語** under **Settings… → General → Language**, or on the first setup screen, to switch to Japanese.
- On first launch, an onboarding flow checks your Claude/Codex login status and helps you log in if needed
- If a Keychain prompt appears, enter your login password and click **"Always Allow"** so you aren't asked again
- Right-click the bar to open Settings (there's no menu bar icon). Reopening the already-running app from Finder or Spotlight also opens Settings
  - **General**: bar edge, appearance, size, always-visible/auto-hide, launch at login
  - **Display**: which items to show (Claude 5h / Week, Codex 30d / secondary window, each Token count)
  - **Accounts**: check connection status, disconnect, or log out
- Drag the bar directly to move it

<p align="center">
  <img src="docs/images/settings_general.png" width="260" alt="Settings: General">
  <img src="docs/images/settings_display.png" width="260" alt="Settings: Display">
  <img src="docs/images/settings_accounts.png" width="260" alt="Settings: Accounts">
</p>

[Onboarding](docs/images/onboarding_1.png) · [Account check](docs/images/onboarding_2.png) · [Keychain instructions](docs/images/onboarding_3.png)

### Privacy & Security

- TokenDock only **reads** your credentials — Claude's from the Keychain (`Claude Code-credentials`), Codex's from `~/.codex/auth.json`. It never writes, refreshes, or persists tokens
- Everything read stays in memory; nothing is written to disk or logged
- Network access is limited to `api.anthropic.com` and `chatgpt.com` — nothing else
- No telemetry or usage data is collected or sent anywhere

### A note on unofficial APIs

TokenDock relies on internal usage APIs of Claude Code and Codex CLI that are not an officially published interface. They may change or stop working at any time without notice.

### Uninstall

```bash
scripts/uninstall.sh
```

Quits the app, removes `TokenDock.app` from `~/Applications` and `/Applications`, and removes its settings (`defaults delete com.pealsh.TokenDock`). It never touches the Keychain or the contents of `~/.claude` / `~/.codex`.

### License

[MIT License](LICENSE)

### For developers: publishing this repo

This branch's history still contains the maintainer's personal Apple Developer Team ID in older commits. To publish without exposing that history, `scripts/make-public-branch.sh` creates a local `public` branch containing only the current tracked tree as a single commit, which the maintainer then pushes themselves:

```bash
scripts/make-public-branch.sh   # creates the local public branch (does not push)
git push origin public:main     # the maintainer runs this themselves, deliberately
```
