# TokenDock 設計書

作成日: 2026-12-06

## 目的

Claude Code と Codex CLI のプラン上限（レート制限）の残りを、画面端に密着した Dock 風バーの円ゲージで常に見えるようにする。リセットまでの時間も常に表示する。

## 対象外

- Anthropic / OpenAI API の課金額
- 手動で決める上限・予算
- claude.ai / ChatGPT（Web版）の上限
- 通知機能

## 技術構成

- SwiftUI ＋ AppKit（`NSPanel`）のネイティブ macOS アプリ
- プロジェクトは XcodeGen（`project.yml`）で生成し、ビルド・テストは `xcodebuild` で実行
- 対象 OS: macOS 26 以上（Liquid Glass を使うため。2026-12-06 変更）
- `Info.plist` で `LSUIElement = YES`（Dock と ⌘Tab に出さない）

## データ取得

### ゲージ一覧

| ID | 表示ラベル | 取得元 | 使うフィールド |
|---|---|---|---|
| `claude5h` | 5h | `claude-limits.json` | `rate_limits.five_hour.used_percentage` / `resets_at` |
| `claudeWeek` | 週 | `claude-limits.json` | `rate_limits.seven_day.used_percentage` / `resets_at` |
| `codexPrimary` | CX | Codex 最新セッションログ | `rate_limits.primary.used_percent` / `resets_at` |
| `codexSecondary` | CX2 | Codex 最新セッションログ | `rate_limits.secondary`（null の時はゲージを出さない） |

`resets_at` はすべて UNIX 秒。残り% = `100 - 使用%`（0〜100 に丸める）。

### Claude Code

Claude Code のステータスライン入力 JSON には `rate_limits.five_hour` / `rate_limits.seven_day` が含まれる。既存の `~/.claude/statusline.sh` の `input=$(cat)` の直後に次の処理（`scripts/statusline-snippet.sh`）を追加し、ファイルに書き出す。既存の表示内容は変えない。

```bash
{
  tokendock_dest="$HOME/Library/Application Support/TokenDock/claude-limits.json"
  tokendock_tmp="$tokendock_dest.tmp.$$"
  mkdir -p "${tokendock_dest%/*}" \
    && printf '%s' "$input" \
       | jq -ce 'select(.rate_limits != null) | {rate_limits, updated_at: now}' > "$tokendock_tmp" \
    && mv "$tokendock_tmp" "$tokendock_dest" \
    || rm -f "$tokendock_tmp"
} 2>/dev/null || true
```

- `rate_limits` が null / 欠落（セッション開始直後、最初の API 応答の前）・空入力・壊れた JSON のときは書かない。前の値を残す（2026-12-06 改訂）
- 一時ファイル（PID 付きの名前）→ `mv` で書き換え、読み取り途中の壊れた JSON と同時実行の競合を防ぐ。失敗したら一時ファイルを消す
- stdout には何も出さず、失敗してもステータスラインを止めない
- `updated_at`（UNIX 秒）で「◯分前に更新」を出す
- 値が更新されるのはステータスラインが描画された時だけ

### Codex CLI

- `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl` のうち更新日時が最新のファイルを選ぶ
- 末尾から読み、`"rate_limits"` を含む最後の行を JSON として解析する
- 更新日時はそのログファイルの更新日時を使う

### 読み直し間隔

- 30 秒ごとに両方を読み直す
- リセットまでの表示は 1 分ごとに再計算する

## 部品

| 部品 | 役割 | 依存 |
|---|---|---|
| `Gauge` | 1 本分の値（ID・ラベル・使用%・リセット時刻・更新時刻） | なし |
| `ClaudeLimitsReader` | `claude-limits.json` の中身 → `[Gauge]` | Foundation |
| `CodexLimitsReader` | ログの行 → `[Gauge]`、最新ログの選択 | Foundation |
| `GaugeColor` | 残り% → 色段階 | なし |
| `ResetFormatter` | 残り秒数 → `↻2h13m` 形式 | なし |
| `UsageStore` | 2 つの Reader を定期実行し、表示用の `[Gauge]` を公開 | Reader 群 |
| `Settings` | 配置・ふるまい・ゲージ ON/OFF・ログイン時起動を `UserDefaults` に保存 | なし |
| `DockPanelController` | `NSPanel` の位置・サイズ・自動で隠す処理 | Settings |
| `RingView` | 1 本分のリング描画 | GaugeColor |
| `DockBarView` | リングの並び・ホバー詳細・右クリックメニュー | 上記 View 群 |

Reader・`GaugeColor`・`ResetFormatter` は UI に依存させず、単体テストできる純粋な関数にする。

## 画面

### バー

- 太さ 68pt。右・左配置では縦バー、上・下配置では横バー
- 画面の端にすき間なく密着する。画面内側の角だけ半径 16pt で丸める
- 背景: Liquid Glass（AppKit `NSGlassEffectView`、style `.regular`、角丸 16pt）。画面端側にガラスを 16pt はみ出させ、ウィンドウで切り落として端側の角を四角く見せる（内側の角だけ丸く見える）。ライト / ダークは外観設定に従う（初期値はシステムに合わせる）。iOS / macOS 標準の見た目に合わせる
- 位置
  - 右・左: 画面の縦方向で中央
  - 上: メニューバーのすぐ下（`visibleFrame` の上端）で横方向中央
  - 下: `visibleFrame` の下端（Dock が下にある時は Dock のすぐ上）で横方向中央
- ウィンドウレベルは `.statusBar`。全スペースに表示（`canJoinAllSpaces`）

### リング（Apple Watch リング風・整理版、2026-12-06 改訂）

- 直径 40pt、線の太さ 6pt、端は丸。12 時の位置から時計回りに残り%ぶん塗る
- 塗りは同じ色の濃淡グラデーション（始点やや薄く → 終点で本来の色）
- 塗っていない部分は同じ色の不透明度 20%
- 矢印は付けない
- 中央は透明、残り%の数字（SF Rounded Bold 13pt・等幅数字、% 記号なし）
- 縦バー: リングの下にラベル、その下にリセットまでの時間（どちらも 10pt・secondary）
- 横バー（上・下配置）: リングの右にラベルとリセット時間を縦に並べる（バーの太さに収める）
- ホバー時の拡大は 1.08 倍（バーからはみ出さない）

### 色（残り%で決める）

| 残り | 色 |
|---|---|
| 50% 超 | 緑 |
| 50% 以下 | 黄 |
| 10% 以下 | オレンジ |
| 5% 以下 | 赤 |

境界はちょうどの値を下の段階に含める（残り 50% は黄、10% はオレンジ、5% は赤）。

### リセットまでの時間

| 残り | 表示 |
|---|---|
| 1 時間未満 | `↻47m` |
| 24 時間未満 | `↻2h13m` |
| 24 時間以上 | `↻3d4h` |
| 過ぎた | `↻--`（残りは 100% として表示） |

### ホバー

- ホバー時はリングの拡大（1.08 倍）と詳細パネルのみ、背景の強調は無し
- バーの内側に詳細を表示: `Claude 週枠 使用92% / 12/6 18:30 にリセット / 3分前に更新`（Liquid Glass の角丸パネル）

### 自動で隠す

- ON の時、バーは画面外に隠れる。隠れ位置は `visibleFrame` の外側（上端ならメニューバーの上、Dock 側なら Dock の上、隣のディスプレイ側ならそのディスプレイ上）になり得るので、隠すアニメーション（スライド＋フェード）の後にウィンドウを `orderOut` し、何も見えず・クリックもできない状態にする。出すときは隠れ位置に置いて表示してからスライドさせる
- 配置した辺の端 4pt にマウスが入ったら 0.2 秒でスライドして出す
- マウスがバーから離れて 1 秒後に隠す

### 右クリックメニュー

- 配置: 右 / 左 / 上 / 下
- 常に表示 / 自動で隠す
- ゲージごとの表示 ON/OFF
- 外観: システムに合わせる / 常にダーク / 常にライト（バーと詳細パネルの外観。2026-12-06 追加）
- ログイン時に起動（`SMAppService.mainApp`）
- 終了

初期値: 右・常に表示・全ゲージ ON・外観はシステムに合わせる・ログイン時起動 OFF。

## 特殊なケース

| 状況 | 表示 |
|---|---|
| `claude-limits.json` が無い | Claude のゲージをグレー、ホバーで「Claude Code を1回起動してください」 |
| `rate_limits` が null（API キー利用など） | 同上、ホバーで「プラン上限のデータがありません」 |
| Codex のログが無い | Codex のゲージをグレー、ホバーで「Codex を1回起動してください」 |
| JSON が壊れている | 直前に読めた値を表示し続ける |
| 表示 ON のゲージが 0 本 | バーに「表示するゲージがありません（右クリックで設定）」 |

## テスト

実装の前にテストを書く。

- `ClaudeLimitsReader`: 正常 JSON / `five_hour` だけある / `rate_limits` null / 壊れた JSON
- `CodexLimitsReader`: `primary` だけ / `secondary` あり / `rate_limits` を含まない行だけ / 複数行から最後の行を選ぶ
- `GaugeColor`: 残り 51 / 50 / 11 / 10 / 6 / 5 / 0
- `ResetFormatter`: 47 分 / 2 時間 13 分 / 3 日 4 時間 / 過去の時刻
- UI は手動確認: 4 方向の配置、常に表示 / 自動で隠す、ホバー、右クリックメニュー

## 追加: 今月の Claude トークン数（2026-12-06 追加）

円ゲージではなく数字の枠を、バーの最後（ゲージの後ろ）に1つ追加する。表示は英語。

```
│ Month │   ← ラベル 10pt secondary
│ 12.3M │   ← 数字 SF Rounded Bold 15pt primary（K / M / B 表記、小数1桁）
```

- 取得元: `~/.claude/projects/` 以下のすべての `*.jsonl`（サブフォルダ・subagents 含む）
- 対象行: `"type":"assistant"` で `message.usage` を持つ行のうち、`timestamp`（ISO8601 UTC）がローカル時刻で今月のもの
- 合計 = `input_tokens + output_tokens + cache_creation_input_tokens + cache_read_input_tokens`
- 重複除去: `message.id` + `requestId` が同じ行は1回だけ数える（ファイルをまたいでも）
- 読み直し: 5 分ごと（アプリ起動時に1回）。更新日時が今月より前のファイルは読まない。前回から変わっていないファイル（パス・サイズ・更新日時が同じ）は前回の結果を使う
- ログは追記専用なので、ファイルごとに最後の改行まで読んだ位置を覚え、増えた分だけ読む。縮んだ・更新日時が戻ったファイルは最初から読み直す。末尾の書きかけ行は完成するまで数えない（2026-12-06 改訂）
- 月が変わったら 0 から数え直す
- ホバー詳細（英語）: `This month: 12.3M tokens` / `In 0.2M · Out 0.4M · Cache 11.7M` / `Updated 3 min ago`
- 右クリック「ゲージ」メニューに `Month tokens` の ON/OFF を追加（初期 ON）
- ログが1つも無い → 数字の代わりに `–`、ホバーで `No Claude Code logs`

## 追加: Claude 使用量 API から直接取得（2026-12-06 追加・ユーザー選択）

Desktop プロジェクトでは graft がステータスラインを上書きするため statusline 方式が動かない。Claude Code の `/usage` と同じ API から直接取る。

- 認証情報: キーチェーンの汎用パスワード（service `Claude Code-credentials`）の JSON `claudeAiOauth.accessToken` / `expiresAt`（ミリ秒）。**読むだけ**。書き込み・トークン更新はしない。トークンはメモリ上だけで扱い、ログ・ファイルに出さない
- リクエスト: `GET https://api.anthropic.com/api/oauth/usage`、ヘッダ `Authorization: Bearer <token>`、`anthropic-beta: oauth-2025-04-20`、`Content-Type: application/json`、タイムアウト 10 秒
- レスポンス: `five_hour` / `seven_day` の `utilization_precise`（無ければ `utilization`、0〜100）と `resets_at`（ISO8601、マイクロ秒の小数・`+00:00`）。null の窓は無視
- 間隔: 5 分。429 のときは Retry-After と 5 分×2^(連続回数−1)（最大 60 分）の長い方だけ待つ。成功で元に戻す
- 状態の扱い: 認証情報が無い → `.missing("Claude Code にログインしてください")`。期限切れ・401・通信エラー・形式エラー → `.corrupt`（前の値を保持）
- API が `.gauges` 以外を返したときは、従来の statusline ファイル（`claude-limits.json`）の結果を使う
- 初回はキーチェーンの許可ダイアログが出る（「常に許可」）
- 読み取った認証情報はメモリ上だけに保持し（保存しない）、`expiresAt` の 60 秒前まで、または API が 401 を返すまで使い回す。キーチェーンを読むのはそのときだけ
- アプリは開発チームの証明書で署名する（ad-hoc 署名だとビルドのたびに別アプリ扱いになり、「常に許可」が無効になるため）

## 追加: Codex 使用量 API・サービス名表示・Codex の今月トークン（2026-12-06 追加）

### Codex 使用量 API
- 認証: `~/.codex/auth.json` の `tokens.access_token` と `tokens.account_id`（読むだけ。書き込み・更新しない。ログに出さない）
- 認証情報はメモリ上だけに保持し、auth.json の更新日時が変わったときか 401 のときだけ読み直す
- `GET https://chatgpt.com/backend-api/wham/usage`、ヘッダ `Authorization: Bearer <token>`、`ChatGPT-Account-Id: <account_id>`、`Accept: application/json`、タイムアウト 10 秒、60 秒ごと。429 のときは Retry-After と 5 分×2^(連続回数−1)（最大 60 分）の長い方だけ待つ。成功で元に戻す
- `rate_limit.primary_window` / `secondary_window`: `used_percent`、`reset_at`（UNIX 秒）、`limit_window_seconds`
- auth.json が無い → `.missing("Codex にログインしてください")`。権限などで読めない auth.json・401・通信エラー・形式エラー → `.corrupt`
- API キー利用（`tokens` が null、または `OPENAI_API_KEY` あり）→ `.missing("Codex は API キー利用のため使用量を取得できません")` を一度返し、30 分は再取得しない
- 認証情報の `description` はトークンも `account_id` も伏せ字にする
- API が `.gauges` 以外のときは従来のセッションログの結果を使う

### サービス名と枠の名前
- 各リングの下: 1 行目にサービス名（`Claude` / `Codex`、9pt・secondary）、2 行目に枠の名前、3 行目にリセットまでの時間（バーの簡素化で置き換え）
- 枠の名前は窓の長さから決める: 5 時間 → `5h`、7 日 → `Week`、30 日 → `30d`、それ以外 → `Nd` / `Nh`、1 時間未満 → `Nm`
- Codex の窓の長さ: API は `limit_window_seconds`、ログは `window_minutes`
- 詳細パネルのタイトルも `Claude 5h` / `Claude Week` / `Codex 30d` の形にそろえる

### 今月のトークン数（Claude と Codex を別々に）
- 枠を 2 つにする: `Claude` + `Token`、`Codex` + `Token`（1 行目サービス名、2 行目 `Token`、3 行目数字）（バーの簡素化で置き換え）
- 右クリック「ゲージ」メニュー: `Claude Token` / `Codex Token` を別々に ON/OFF（初期 ON）。既存の設定 `showMonthTokens` は `Claude Token` として引き継ぐ（設定キー自体は変更しない）
- Codex の今月分: `~/.codex/sessions/**/rollout-*.jsonl` の `payload.type == "token_count"` 行の `info.total_token_usage.total_tokens`（セッション内の累計）。セッションごとに「今月の最後の累計 − 今月より前の最後の累計（無ければ 0）」を合計する（累計が巻き戻ったセッションは 0 として扱い、マイナスにしない）。Claude と同じく、追記された分だけ読む
- 詳細パネル（日本語）: 1 行目 `Codex 今月 1.0M トークン` / 2 行目 `入力 2.9M・出力 0.2M・キャッシュ 2.2M` / 3 行目 `ResetFormatter.updatedAgo`（例: `3分前に更新`）。ログが無いとき: `Codex 今月のトークン` / `Codex のログがありません`

## 追加: 接続状態とログインの入口（右クリックメニュー、2026-12-06 追加）

右クリックメニューの一番上に「接続」セクションを置く（クリックできない表示行＋ログイン操作）。

```
Claude  ● 接続済み
Codex   ○ 未ログイン
Codex にログイン…
─────────
配置 ▸ …
```

- 状態は各サービスの直近の API 結果から決める:
  - `.gauges` → `● 接続済み`
  - `.missing` → `○ 未ログイン`
  - キーチェーン拒否 → `△ キーチェーンの許可が必要`（読み取り側が失敗理由 `keychainDenied` を明示して返す。待ち時間の長さからは推測しない）
  - それ以外の `.corrupt` → `△ 接続エラー`
  - まだ一度も取得していない → `… 確認中`
- `〜にログイン…` は「接続済み」以外のときだけ出す。押すと一時的な `.command` ファイル（中身は `claude auth login` または `codex login`）を作り、`NSWorkspace.open` でターミナルを開いて実行する。Automation 権限は使わない
- ログインの成否は TokenDock 側では判定しない。次の API ポーリング（60 秒以内）で状態が自動で変わる。メニューを開いたときに、最後の取得から 60 秒以上たっていればすぐ再取得し、開いている間に結果が届けば「接続」セクションをその場で書き換える
- Claude がキーチェーン拒否のときは `Claude の取得を再試行` も出す（`Claude にログイン…` の上）。押すと 30 分の待ちを解除してすぐ取得する
- `.command` ファイルが書けなかったときはビープを鳴らし、次にメニューを開いたとき一番上に `ログインの起動に失敗しました` を出す

## 追加: AI の自動認識・Gemini CLI・バーの簡素化（2026-12-06 追加）

（自動認識と Gemini CLI は 2026-12-06 ユーザー判断で保留）

### 自動認識
- 対応サービス（Claude / Codex / Gemini）ごとに「ログイン情報があり、期限が切れていない」なら自動で表示、そうでなければそのサービスのリングと Month 枠をバーから外す（灰色で残さない）
- 右クリックの「接続」セクションには全サービスを出し、未ログインなら `〜にログイン…`（Gemini は `gemini` を起動）
- 設定の「ゲージ」メニューのON/OFFは、表示対象になったものにだけ効く
- サービスの追加は `Provider` を1つ実装するだけで済む作り（共通プロトコル: 認証情報の有無・取得・ゲージ・ログインコマンド）

### Gemini CLI
- 認証: `~/.gemini/oauth_creds.json` の `access_token` / `expiry_date`（ミリ秒）。読むだけ。期限切れなら「未ログイン扱い」（ターミナルで `gemini` を使うと更新される）。トークンの更新はしない
- 取得: `POST https://cloudcode-pa.googleapis.com/v1internal:loadCodeAssist`（`cloudaicompanionProject` を得る）→ `POST …/v1internal:retrieveUserQuota`（`{"project": …}`）。レスポンス形式はインストール済み gemini-cli の同梱コードの型定義に従う
- 表示: 残りが最も少ないバケット1つをリングにする。枠の名前はリセットまでの長さから `WindowName` で決める（1日なら `Day`）
- 共通の APISession（キャッシュなし・リダイレクト拒否）を使い、ホスト `cloudcode-pa.googleapis.com` を確認する
- Gemini の今月トークン数は扱わない

### バーの簡素化
- リングの下は1行だけ: `Claude 5h` / `Claude Week` / `Codex 30d` / `Gemini Day`（9pt semibold・secondary）。リセット時間はバーに出さず、ホバー詳細だけに出す
- Token 枠: 数字（SF Rounded Bold 15pt）の下に `Claude Token` / `Codex Token`（9pt）の1行
- 1枠の長さ（slotLength）を 92pt → 72pt に縮める。横バーでも同じ縦積み（リング＋1行）

## 追加: サイズ切替と枠の表示選択（2026-12-07 追加）

### サイズ
- 右クリックメニュー「サイズ ▸ 小 / 中 / 大」（倍率 0.8 / 1.0 / 1.25、初期は中）。設定キー `size`
- バーの太さ・枠の長さ・余白・リング直径と線幅・文字サイズ・角丸・ガラスのはみ出し・詳細パネルの位置計算をすべて倍率でそろえる（DockLayout の定数は倍率を掛けた値を使う）

### 枠の表示選択
- 各サービスが返す窓をすべてゲージにできる: Claude は 5h / Week、Codex は API・ログの primary / secondary（窓の長さで 5h / Week / 30d などと命名）
- 「ゲージ」メニューの項目名は実際の枠名にする（`Claude 5h` / `Claude Week` / `Codex 30d` …）。まだデータが無い枠は `Codex 主枠` / `Codex 副枠` と表示
- Claude には 30 日の上限枠が無いため 30d は出ない（月の使用量は `Claude Token` で見る）

## 追加: サイズを自由に・位置をドラッグで（2026-12-07 追加、上の「サイズ」節を置き換え）

### サイズ（自由）
- 小/中/大ではなく連続値 `scale` 0.6〜1.6（初期 1.0、設定キー `scale`）。右クリックメニュー「サイズ」にスライダー（NSMenuItem のカスタムビュー、0.05 刻み）。動かしている間もバーが追従する
- 旧 `size` 設定があれば 小→0.8 / 中→1.0 / 大→1.25 として引き継ぐ

### 位置（端に密着したままドラッグ）
- バーをドラッグ（4pt 以上動いたらドラッグ扱い。それ未満はクリック・ホバーのまま）すると、端に沿って移動する
- 離した位置が別の辺に近い（カーソルからその辺まで 80pt 以内で、今の辺より近い）ときは、その辺に吸着する
- 位置は辺に沿った中心の割合 `offset`（0〜1、初期 0.5、設定キー `offset`）で保存し、バーが画面からはみ出さないよう収める
- ドラッグ中は詳細パネルを閉じ、自動で隠す処理を止める
