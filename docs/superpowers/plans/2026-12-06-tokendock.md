# TokenDock Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Claude Code と Codex CLI のプラン上限の残りを、画面端に密着した Dock 風バーのリングで表示する macOS 常駐アプリを作る。

**Architecture:** データ取得（Reader）・判定（GaugeLevel / ResetFormatter）・状態（UsageStore / AppSettings）・配置計算（DockLayout）は UI に依存しない純粋なコードにして単体テストする。表示は SwiftUI、画面端への固定・自動で隠す・詳細表示は `NSPanel` を持つ `DockPanelController` が担う。

**Tech Stack:** Swift（Swift 5 言語モード）/ SwiftUI / AppKit / XCTest / XcodeGen / xcodebuild

**Spec:** `docs/superpowers/specs/2026-12-06-tokendock-design.md`

## Global Constraints

- 対象 OS: macOS 26 以上（`deploymentTarget: "26.0"`。Liquid Glass のため 2026-12-06 に 14.0 から引き上げ）
- `LSUIElement = YES`（Dock と ⌘Tab に出さない）
- 外部ライブラリは使わない
- バーの太さ 68pt、内側の角だけ半径 16pt、背景 `NSGlassEffectView` `.regular`（画面端側に 16pt はみ出させてウィンドウで切り落とす）
- 外観設定: システムに合わせる / 常にダーク / 常にライト（初期値: システムに合わせる）
- リング直径 40pt、線の太さ 6pt、端は丸、12 時から時計回り、同じ色の濃淡グラデーション、下地は同じ色の不透明度 20%、矢印なし、中央は透明で残り%の数字（切り捨て。色も同じ切り捨て値で決める）
- バーの最後に今月の Claude トークン数の枠（`Month`、英語表記、`showMonthTokens` 初期 ON）
- 色: 残り 50% 超=緑 / 50% 以下=黄 / 10% 以下=オレンジ / 5% 以下=赤（境界は下の段階に含める）
- リセット表示: 1 時間未満 `↻47m` / 24 時間未満 `↻2h13m` / 24 時間以上 `↻3d4h` / 過ぎた `↻--`（残り 100% 扱い）
- 読み直し 30 秒ごと、リセット表示の再計算 1 分ごと
- データファイル: `~/Library/Application Support/TokenDock/claude-limits.json`
- Codex ログ: `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`、`rate_limits` は `payload.rate_limits`
- 初期値: 右・常に表示・全ゲージ ON・外観はシステムに合わせる・Month ON・ログイン時起動 OFF（ログイン時起動は実際のログイン項目の状態を読む）
- 自動で隠したバーは `orderOut` で画面から外す（隠れ位置がメニューバー・Dock・隣のディスプレイに重なるため）
- UI 文言は日本語、spec の文言をそのまま使う

## Review Focus

1. **Codex ログが巨大（数十 MB）** — 毎回ファイル全体を読まずに末尾から読む。Task 4 で 「末尾 256KB だけ読む」テストを追加。
2. **`claude-limits.json` が書き込み途中** — `.corrupt` を返し、前の値を保持する。Task 3 と Task 5 でテスト。
3. **画面が複数ある / メインディスプレイが変わった** — `NSScreen.main` ではなくメニューバーのある画面（`NSScreen.screens.first`）に置き、`didChangeScreenParametersNotification` で配置し直す。Task 7 で手動確認項目に入れる。
4. **使用%が 100 を超える・負の値** — 残り% は 0〜100 に丸める。Task 1 でテスト。
5. **`secondary` が途中で null になった** — `codexSecondary` のゲージは消える（前の値を残さない）。Task 5 でテスト。

---

## ファイル構成

```
TokenDock/
  project.yml
  TokenDock/
    App/TokenDockApp.swift          アプリ起点（AppDelegate で DockPanelController を起動）
    App/Info.plist
    Model/Gauge.swift               GaugeID / Gauge / ReadResult
    Model/GaugeLevel.swift          残り% → 色段階
    Model/ResetFormatter.swift      リセットまでの文字列
    Data/ClaudeLimitsReader.swift
    Data/CodexLimitsReader.swift
    State/UsageStore.swift          GaugeSlot / merge / 定期読み直し
    State/AppSettings.swift         DockEdge / 設定保存
    UI/DockLayout.swift             配置計算
    UI/RingView.swift
    UI/DockBarView.swift
    UI/DetailView.swift
    UI/DockPanelController.swift
  TokenDockTests/
    GaugeTests.swift  GaugeLevelTests.swift  ResetFormatterTests.swift
    ClaudeLimitsReaderTests.swift  CodexLimitsReaderTests.swift
    UsageStoreTests.swift  AppSettingsTests.swift  DockLayoutTests.swift
```

共通テストコマンド（以下 `TEST`）:

```bash
xcodegen generate && xcodebuild test -project TokenDock.xcodeproj -scheme TokenDock -destination 'platform=macOS' -quiet
```

---

### Task 1: プロジェクト雛形・Gauge・GaugeLevel

**Files:**
- Create: `project.yml`, `TokenDock/App/TokenDockApp.swift`, `TokenDock/App/Info.plist`, `TokenDock/Model/Gauge.swift`, `TokenDock/Model/GaugeLevel.swift`, `.gitignore`
- Test: `TokenDockTests/GaugeTests.swift`, `TokenDockTests/GaugeLevelTests.swift`

**Interfaces:**
- Produces:
  ```swift
  enum GaugeID: String, CaseIterable, Codable { case claude5h, claudeWeek, codexPrimary, codexSecondary }
  // 表示ラベル: "5h" / "週" / "CX" / "CX2"、詳細用の名前: "Claude 5時間枠" / "Claude 週枠" / "Codex 主枠" / "Codex 副枠"
  extension GaugeID { var label: String; var title: String }
  struct Gauge: Equatable { let id: GaugeID; let usedPercent: Double; let resetsAt: Date; let updatedAt: Date
                            func remainingPercent(now: Date) -> Double }
  enum ReadResult: Equatable { case gauges([Gauge]); case missing(String); case corrupt }
  enum GaugeLevel: Equatable { case green, yellow, orange, red
                               static func forRemaining(_ remaining: Double) -> GaugeLevel }
  ```

- [ ] **Step 1: 雛形を作る**
  `project.yml`: アプリ target `TokenDock`（macOS 14.0、`INFOPLIST_FILE: TokenDock/App/Info.plist`、`LSUIElement: true`）、unit test target `TokenDockTests`（host なしで `TokenDock` を `@testable import`）、scheme `TokenDock` に test target を含める。`TokenDockApp.swift` は `@main` で空の `Settings { EmptyView() }` だけ。`.gitignore` に `TokenDock.xcodeproj/`、`DerivedData/`、`.DS_Store`。

- [ ] **Step 2: 失敗するテストを書く**

```swift
// GaugeTests
func test_remaining_is_100_minus_used() { XCTAssertEqual(g(used: 28, resetIn: 3600).remainingPercent(now: now), 72) }
func test_remaining_clamped_when_over_100() { XCTAssertEqual(g(used: 130, resetIn: 3600).remainingPercent(now: now), 0) }
func test_remaining_clamped_when_negative() { XCTAssertEqual(g(used: -5, resetIn: 3600).remainingPercent(now: now), 100) }
func test_remaining_is_100_after_reset() { XCTAssertEqual(g(used: 90, resetIn: -1).remainingPercent(now: now), 100) }
func test_labels() { XCTAssertEqual(GaugeID.claudeWeek.label, "週"); XCTAssertEqual(GaugeID.codexPrimary.label, "CX") }

// GaugeLevelTests
func test_levels() {
  XCTAssertEqual(GaugeLevel.forRemaining(51), .green)
  XCTAssertEqual(GaugeLevel.forRemaining(50), .yellow)
  XCTAssertEqual(GaugeLevel.forRemaining(11), .yellow)
  XCTAssertEqual(GaugeLevel.forRemaining(10), .orange)
  XCTAssertEqual(GaugeLevel.forRemaining(6), .orange)
  XCTAssertEqual(GaugeLevel.forRemaining(5), .red)
  XCTAssertEqual(GaugeLevel.forRemaining(0), .red)
}
```
（`g(used:resetIn:)` は `Gauge(id: .claude5h, usedPercent:, resetsAt: now + resetIn, updatedAt: now)` を返すテスト内ヘルパー、`now` は固定の `Date(timeIntervalSince1970: 1_800_000_000)`）

- [ ] **Step 3: `TEST` を実行して失敗を確認** — Expected: コンパイルエラー（`Gauge` 未定義）
- [ ] **Step 4: `Gauge.swift` / `GaugeLevel.swift` を実装** — `remainingPercent` は `now >= resetsAt` なら 100、それ以外は `min(max(100 - usedPercent, 0), 100)`
- [ ] **Step 5: `TEST` を実行** — Expected: `** TEST SUCCEEDED **`
- [ ] **Step 6: Commit** — `git add -A && git commit -m "feat: プロジェクト雛形と Gauge / GaugeLevel"`

---

### Task 2: ResetFormatter

**Files:**
- Create: `TokenDock/Model/ResetFormatter.swift`
- Test: `TokenDockTests/ResetFormatterTests.swift`

**Interfaces:**
- Produces:
  ```swift
  enum ResetFormatter {
    static func short(until resetsAt: Date, now: Date) -> String        // "↻47m" など
    static func absolute(_ resetsAt: Date, calendar: Calendar) -> String // "12/6 18:30 にリセット"
    static func updatedAgo(_ updatedAt: Date, now: Date) -> String       // "3分前に更新" / "たった今更新"(60秒未満)
  }
  ```

- [ ] **Step 1: 失敗するテストを書く**

```swift
func test_under_hour() { XCTAssertEqual(ResetFormatter.short(until: now + 47*60, now: now), "↻47m") }
func test_under_day() { XCTAssertEqual(ResetFormatter.short(until: now + 2*3600 + 13*60, now: now), "↻2h13m") }
func test_over_day() { XCTAssertEqual(ResetFormatter.short(until: now + 3*86400 + 4*3600 + 59*60, now: now), "↻3d4h") }
func test_past() { XCTAssertEqual(ResetFormatter.short(until: now - 1, now: now), "↻--") }
func test_exactly_now_is_past() { XCTAssertEqual(ResetFormatter.short(until: now, now: now), "↻--") }
func test_absolute() { /* Asia/Tokyo の Calendar で 2026-12-06 18:30 → "12/6 18:30 にリセット" */ }
func test_updated_ago() { XCTAssertEqual(ResetFormatter.updatedAgo(now - 180, now: now), "3分前に更新")
                          XCTAssertEqual(ResetFormatter.updatedAgo(now - 30, now: now), "たった今更新") }
```

- [ ] **Step 2: `TEST` で失敗を確認**
- [ ] **Step 3: 実装** — 分・時・日は切り捨て。59 秒残りは `↻0m`
- [ ] **Step 4: `TEST` で成功を確認**
- [ ] **Step 5: Commit** — `feat: リセットまでの表示`

---

### Task 3: ClaudeLimitsReader

**Files:**
- Create: `TokenDock/Data/ClaudeLimitsReader.swift`
- Test: `TokenDockTests/ClaudeLimitsReaderTests.swift`

**Interfaces:**
- Consumes: `Gauge`, `GaugeID`, `ReadResult`（Task 1）
- Produces:
  ```swift
  enum ClaudeLimitsReader {
    static let defaultURL: URL  // ~/Library/Application Support/TokenDock/claude-limits.json
    static func parse(_ data: Data) -> ReadResult
    static func read(from url: URL = defaultURL) -> ReadResult
  }
  ```
  入力形式: `{"rate_limits":{"five_hour":{"used_percentage":28.0,"resets_at":1800003600},"seven_day":{...}},"updated_at":1800000000.5}`

- [ ] **Step 1: 失敗するテストを書く**

```swift
func test_both_windows() // → .gauges([claude5h used 28 resetsAt 1800003600, claudeWeek ...])、updatedAt は updated_at
func test_only_five_hour() // seven_day なし → claude5h の1本だけ
func test_rate_limits_null() // {"rate_limits":null,"updated_at":1} → .missing("プラン上限のデータがありません")
func test_corrupt() // Data("{\"rate_li".utf8) → .corrupt
func test_missing_file() // 存在しない URL → .missing("Claude Code を1回起動してください")
```

- [ ] **Step 2: `TEST` で失敗を確認**
- [ ] **Step 3: 実装** — `Decodable` 構造体で decode。`five_hour` と `seven_day` が両方無い場合も `.missing("プラン上限のデータがありません")`
- [ ] **Step 4: `TEST` で成功を確認**
- [ ] **Step 5: Commit** — `feat: Claude Code の上限データ読み取り`

---

### Task 4: CodexLimitsReader

**Files:**
- Create: `TokenDock/Data/CodexLimitsReader.swift`
- Test: `TokenDockTests/CodexLimitsReaderTests.swift`

**Interfaces:**
- Consumes: Task 1 の型
- Produces:
  ```swift
  enum CodexLimitsReader {
    static let defaultRoot: URL  // ~/.codex/sessions
    static func parse(jsonl: String, updatedAt: Date) -> ReadResult
    static func latestLog(in root: URL) -> URL?
    static func tail(of url: URL, maxBytes: Int = 256 * 1024) -> String
    static func read(root: URL = defaultRoot) -> ReadResult
  }
  ```
  対象行: `{"type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":5.0,"window_minutes":43200,"resets_at":1797549005},"secondary":null,...}}}`

- [ ] **Step 1: 失敗するテストを書く**

```swift
func test_primary_only() // secondary null → codexPrimary の1本、used 5、resetsAt 1797549005
func test_with_secondary() // → codexPrimary と codexSecondary の2本
func test_last_matching_line_wins() // used_percent 5 の行の後に 9 の行 → used 9
func test_no_rate_limits_lines() // → .missing("Codex を1回起動してください")
func test_skips_broken_lines() // 壊れた行が混じっても読める行から取る
func test_latest_log_picks_newest_mtime() // 一時ディレクトリに 2026/12/04 と 2026/12/05 のファイル、mtime を設定 → 新しい方
func test_latest_log_nil_when_empty() // 空ディレクトリ → nil
func test_tail_reads_only_last_bytes() // 1MB のファイル → tail の結果は 256KB 以下で、最後の行を含む
```

- [ ] **Step 2: `TEST` で失敗を確認**
- [ ] **Step 3: 実装** — `latestLog` は `FileManager.enumerator` で `rollout-*.jsonl` を走査し `contentModificationDate` 最大を選ぶ。`tail` は `FileHandle.seek` で末尾から読み、先頭の欠けた行を捨てる。`parse` は行を後ろから見て `"rate_limits"` を含み decode できる最初の行を使う。`read` のフォルダ無し・ログ無しは `.missing("Codex を1回起動してください")`、`updatedAt` はファイルの mtime
- [ ] **Step 4: `TEST` で成功を確認**
- [ ] **Step 5: Commit** — `feat: Codex の上限データ読み取り`

---

### Task 5: AppSettings と UsageStore

**Files:**
- Create: `TokenDock/State/AppSettings.swift`, `TokenDock/State/UsageStore.swift`
- Test: `TokenDockTests/AppSettingsTests.swift`, `TokenDockTests/UsageStoreTests.swift`

**Interfaces:**
- Consumes: Task 1〜4
- Produces:
  ```swift
  enum DockEdge: String, CaseIterable { case right, left, top, bottom }  // メニュー表示名: 右/左/上/下
  @MainActor final class AppSettings: ObservableObject {
    init(defaults: UserDefaults = .standard)
    @Published var edge: DockEdge          // 初期 .right
    @Published var autoHide: Bool          // 初期 false
    @Published var enabledGauges: Set<GaugeID>  // 初期 全部
    @Published var launchAtLogin: Bool     // 初期 false。変更時に SMAppService.mainApp を register/unregister
  }
  struct GaugeSlot: Equatable { let id: GaugeID; let gauge: Gauge?; let message: String? }  // gauge nil = グレー表示
  @MainActor final class UsageStore: ObservableObject {
    @Published private(set) var slots: [GaugeID: GaugeSlot]
    @Published private(set) var now: Date
    nonisolated static func merge(previous: [GaugeID: GaugeSlot], claude: ReadResult, codex: ReadResult) -> [GaugeID: GaugeSlot]
    static func visible(_ slots: [GaugeID: GaugeSlot], enabled: Set<GaugeID>) -> [GaugeSlot]  // GaugeID.allCases の順
    func start()  // 即時1回＋30秒ごとに読み直し（読み取りはバックグラウンド）、60秒ごとに now 更新
  }
  ```

- [ ] **Step 1: 失敗するテストを書く**

```swift
// AppSettingsTests（UserDefaults(suiteName: UUID().uuidString) を使う）
func test_defaults() // edge .right, autoHide false, enabledGauges == Set(GaugeID.allCases), launchAtLogin false
func test_persists() // edge = .bottom, enabledGauges = [.claude5h] → 同じ defaults で作り直しても同じ値
// launchAtLogin の永続化は SMAppService を呼ぶためテストしない

// UsageStoreTests
func test_merge_ok() // claude .gauges(2本), codex .gauges(1本) → 3スロット、すべて gauge あり
func test_merge_missing_sets_message() // claude .missing("X") → claude5h と claudeWeek が gauge nil、message "X"
func test_merge_corrupt_keeps_previous() // previous に claude5h あり、claude .corrupt → claude5h は previous と同じ
func test_merge_secondary_disappears() // previous に codexSecondary あり、codex .gauges([primaryだけ]) → codexSecondary キーなし
func test_visible_filters_and_orders() // enabled [.codexPrimary, .claude5h] → [claude5h, codexPrimary] の順
```

- [ ] **Step 2: `TEST` で失敗を確認**
- [ ] **Step 3: 実装** — `merge` の規則: `.gauges` はその Reader 担当の ID を全部置き換え（含まれない ID は削除。ただし Claude 側で片方だけ欠けたら欠けた方も削除）、`.missing(msg)` は担当 ID（Claude: 5h・週、Codex: 主枠のみ）を `gauge nil, message msg` に、`.corrupt` は previous を維持。`enabledGauges` は `[String]` で保存
- [ ] **Step 4: `TEST` で成功を確認**
- [ ] **Step 5: Commit** — `feat: 設定と使用量ストア`

---

### Task 6: DockLayout（配置計算）

**Files:**
- Create: `TokenDock/UI/DockLayout.swift`
- Test: `TokenDockTests/DockLayoutTests.swift`

**Interfaces:**
- Consumes: `DockEdge`（Task 5）
- Produces:
  ```swift
  enum DockLayout {
    static let thickness: CGFloat = 68
    static let slotLength: CGFloat = 92   // リング44 + ラベル + リセット表示 + 余白
    static let spacing: CGFloat = 8
    static let padding: CGFloat = 16
    static let emptyLength: CGFloat = 200 // ゲージ0本の時のメッセージ用
    static func length(slotCount: Int) -> CGFloat  // 0 → emptyLength、n → padding*2 + n*slotLength + (n-1)*spacing
    static func frame(edge: DockEdge, visibleFrame: CGRect, length: CGFloat, hidden: Bool) -> CGRect
    static func hotZone(edge: DockEdge, screenFrame: CGRect) -> CGRect   // 端の 4pt
    static func detailFrame(edge: DockEdge, barFrame: CGRect, slotIndex: Int, size: CGSize) -> CGRect // バーの内側隣、スロット中央に揃える
  }
  ```

- [ ] **Step 1: 失敗するテストを書く**（`visibleFrame = CGRect(x: 0, y: 80, width: 1440, height: 795)`）

```swift
func test_length() { XCTAssertEqual(DockLayout.length(slotCount: 3), 16*2 + 3*92 + 2*8); XCTAssertEqual(DockLayout.length(slotCount: 0), 200) }
func test_right() // frame == CGRect(x: 1440-68, y: 80 + (795-L)/2, width: 68, height: L)
func test_left()  // x: 0
func test_top()   // CGRect(x: (1440-L)/2, y: 80+795-68, width: L, height: 68)
func test_bottom() // y: 80
func test_hidden_right_is_offscreen() // hidden: true → minX == visibleFrame.maxX
func test_hidden_top_is_offscreen()   // hidden: true → minY == visibleFrame.maxY
func test_hot_zone_right() // CGRect(x: screen.maxX-4, y: screen.minY, width: 4, height: screen.height)
func test_detail_right_is_left_of_bar() // detailFrame.maxX == barFrame.minX - 8、中央Yがスロット中央と一致
```

- [ ] **Step 2: `TEST` で失敗を確認**
- [ ] **Step 3: 実装**（座標は AppKit の左下原点）
- [ ] **Step 4: `TEST` で成功を確認**
- [ ] **Step 5: Commit** — `feat: バーの配置計算`

---

### Task 7: 画面（RingView・DockBarView・DetailView・DockPanelController）

UI は手動確認。ここで全部つないでアプリとして動かす。

**Files:**
- Create: `TokenDock/UI/RingView.swift`, `TokenDock/UI/DockBarView.swift`, `TokenDock/UI/DetailView.swift`, `TokenDock/UI/DockPanelController.swift`
- Modify: `TokenDock/App/TokenDockApp.swift`（`@NSApplicationDelegateAdaptor` で `AppSettings`・`UsageStore`・`DockPanelController` を作り `start()`）

**Interfaces:**
- Consumes: Task 1〜6 のすべて
- Produces:
  ```swift
  struct RingView: View { let slot: GaugeSlot; let now: Date; let isHovered: Bool }
  struct DockBarView: View { @ObservedObject var store: UsageStore; @ObservedObject var settings: AppSettings
                             var onHover: (Int?) -> Void }  // ホバー中のスロット番号
  struct DetailView: View { let slot: GaugeSlot; let now: Date }
  @MainActor final class DockPanelController { init(store: UsageStore, settings: AppSettings); func start() }
  ```

- [ ] **Step 1: RingView** — Global Constraints のリング仕様どおり。色: 緑 `#34C759`、黄 `#FFD60A`、オレンジ `#FF9F0A`、赤 `#FF453A`。`gauge == nil` はグレー `#636366` で数字の代わりに `–`。中央は黒い円、数字は `.monospacedDigit()` 12pt bold。12 時の矢印は SF Symbol `arrow.up` 7pt bold、黒。ホバー中は `scaleEffect(1.15)` を 0.15 秒で。下にラベル 10pt、リセット表示 9pt（`ResetFormatter.short`、gauge nil は非表示）
- [ ] **Step 2: DockBarView** — 縦配置は `VStack`、横配置は `HStack`。背景は `NSVisualEffectView`（`.hudWindow`、`.behindWindow`、darkAqua）を `UnevenRoundedRectangle` で内側の角だけ 16pt 丸めて切り抜く。0 本の時は「表示するゲージがありません（右クリックで設定）」。右クリックメニュー（`.contextMenu`）: 配置 右/左/上/下（チェック付き）・常に表示/自動で隠す・ゲージごとの ON/OFF・ログイン時に起動・終了
- [ ] **Step 3: DetailView** — 1 行目 `title 使用NN%`、2 行目 `ResetFormatter.absolute`、3 行目 `ResetFormatter.updatedAgo`。gauge nil の時は `title` と `message` のみ。背景はバーと同じすりガラス、角丸 10pt
- [ ] **Step 4: DockPanelController** — バー用と詳細用の `NSPanel`（`.borderless, .nonactivatingPanel`、`level = .statusBar`、`collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]`、`hasShadow = false`、`backgroundColor = .clear`）。画面は `NSScreen.screens.first`。`settings` と `store.slots` の変化、`NSApplication.didChangeScreenParametersNotification` で `DockLayout.frame` を再計算。自動で隠す: `NSEvent.addGlobalMonitorForEvents(.mouseMoved)` ＋ `addLocalMonitor` で `hotZone` に入ったら `NSAnimationContext` 0.2 秒で表示、バー外に出て 1 秒後に隠す。`onHover` でスロット番号が来たら詳細パネルを `DockLayout.detailFrame` に表示、nil で隠す
- [ ] **Step 5: ビルドして起動**

```bash
xcodegen generate && xcodebuild -project TokenDock.xcodeproj -scheme TokenDock -configuration Debug -derivedDataPath build -quiet && open build/Build/Products/Debug/TokenDock.app
```
Expected: 右端にバーが出る。Codex のリングに値が出る（Claude はグレー、Task 8 で値が入る）

- [ ] **Step 6: 手動確認**
  1. 右・左・上・下 を切り替え → どれも端にすき間なく密着、内側の角だけ丸い
  2. 自動で隠す ON → 隠れる → 端にマウス → 0.2 秒で出る → 離れて 1 秒で隠れる
  3. リングにホバー → 拡大し、内側に詳細が出る
  4. ゲージを全部 OFF → メッセージが出る
  5. 外部ディスプレイ接続中でもメニューバーのある画面に出る
  6. Dock と ⌘Tab に出ない
- [ ] **Step 7: `TEST` を実行して既存テストが通ることを確認**
- [ ] **Step 8: Commit** — `feat: Dock 風バーの画面`

---

### Task 8: statusline.sh 連携と最終確認

**Files:**
- Modify: `~/.claude/statusline.sh`（`input=$(cat)` の直後に追記。リポジトリ外なのでコミット対象外）
- Create: `scripts/statusline-snippet.sh`（追記内容の控え、README 代わり）

- [ ] **Step 1: 変更前にバックアップ** — `cp ~/.claude/statusline.sh ~/.claude/statusline.sh.bak-tokendock`
- [ ] **Step 2: 追記** — spec「Claude Code」節のコードをそのまま `input=$(cat)` の直後に入れ、同じ内容を `scripts/statusline-snippet.sh` に保存
- [ ] **Step 3: 単体確認**

```bash
echo '{"model":{"display_name":"Opus"},"rate_limits":{"five_hour":{"used_percentage":28,"resets_at":1800003600}}}' | ~/.claude/statusline.sh; echo; cat ~/Library/Application\ Support/TokenDock/claude-limits.json
```
Expected: 1 行目に従来どおり `Opus | 0 tok`、ファイルに `{"rate_limits":{"five_hour":...},"updated_at":...}`

- [ ] **Step 4: 実データ確認** — Claude Code で 1 回やり取り → 30 秒以内に TokenDock の 5h・週のリングに値が出て、`/usage` の表示と残り% が一致する
- [ ] **Step 5: Commit** — `git add scripts && git commit -m "chore: statusline 連携スニペット"`

---

### Task 9: 今月の Claude トークン数（2026-12-06 追加）

Spec: 「追加: 今月の Claude トークン数」節。表示は英語。

**Files:**
- Create: `TokenDock/Model/TokenCount.swift`, `TokenDock/Data/ClaudeMonthlyScanner.swift`, `TokenDock/UI/MonthTileView.swift`
- Modify: `TokenDock/State/AppSettings.swift`, `TokenDock/State/UsageStore.swift`, `TokenDock/UI/DockBarView.swift`, `TokenDock/UI/DetailView.swift`, `TokenDock/UI/DockMenu.swift`, `TokenDock/UI/DockPanelController.swift`
- Test: `TokenDockTests/TokenCountTests.swift`, `TokenDockTests/ClaudeMonthlyScannerTests.swift`, `TokenDockTests/AppSettingsTests.swift`, `TokenDockTests/UsageStoreTests.swift`

**Interfaces:**
- Produces:
  ```swift
  struct TokenCount: Equatable { var input = 0, output = 0, cacheCreation = 0, cacheRead = 0
                                 var total: Int { get }; static func + (l: TokenCount, r: TokenCount) -> TokenCount }
  enum TokenFormatter { static func compact(_ n: Int) -> String }  // 950→"950", 1_234→"1.2K", 12_345_678→"12.3M", 3_400_000_000→"3.4B"
  struct MonthlyUsage: Equatable { let tokens: TokenCount; let updatedAt: Date }
  final class ClaudeMonthlyScanner {                      // NOT main-actor; called off the main thread
    init(root: URL = ClaudeMonthlyScanner.defaultRoot)    // ~/.claude/projects
    static func parse(_ text: String, month: DateInterval) -> [String: TokenCount]  // key = "\(message.id)|\(requestId)"
    func scan(now: Date, calendar: Calendar = .current) -> MonthlyUsage?            // nil = no jsonl files at all
  }
  // AppSettings: @Published var showMonthTokens: Bool (key "showMonthTokens", default true)
  // UsageStore: @Published private(set) var monthly: MonthlyUsage?; @Published private(set) var monthlyMissing: Bool
  //             init gains `scanMonthly: @escaping @Sendable () -> MonthlyUsage?` (default uses a shared scanner + Date())
  //             start(): immediate scan + 300s timer
  ```
- Layout: the month tile is one more slot after the gauge slots (same `DockLayout.slotLength`), so `DockLayout.length(slotCount: visible.count + (showMonthTokens ? 1 : 0))` and `detailFrame(slotIndex: visible.count)` for its hover. DockLayout itself is unchanged.

- [ ] **Step 1: 失敗するテストを書く**

```swift
// TokenCountTests
func test_total() // TokenCount(input:1, output:2, cacheCreation:3, cacheRead:4).total == 10
func test_compact() // 0→"0", 950→"950", 1_234→"1.2K", 12_345_678→"12.3M", 3_400_000_000→"3.4B", 999_999→"1.0M"

// ClaudeMonthlyScannerTests（month = 2026-12 Asia/Tokyo の DateInterval）
func test_parse_sums_assistant_usage() // assistant 行2つ（別 id）→ 2キー、各 TokenCount が usage と一致
func test_parse_dedupes_same_id_and_request() // 同じ message.id + requestId の行2つ → 1キー
func test_parse_ignores_other_months() // timestamp "2026-11-30T14:59:59Z"（JST 11/30 23:59）→ 除外、"2026-11-30T15:00:00Z"（JST 12/1 0:00）→ 含む
func test_parse_ignores_non_assistant_and_broken_lines()
func test_scan_dedupes_across_files() // 一時ディレクトリに同じ行を含む2ファイル → total は1回分
func test_scan_skips_files_older_than_month() // mtime を先月にしたファイルは数えない
func test_scan_reuses_cache_for_unchanged_files() // 2回目の scan で内容を変えずに mtime/size 同じ → 同じ結果（キャッシュ経由）、ファイル追記後 → 増える
func test_scan_nil_when_no_logs() // 空ディレクトリ → nil

// AppSettingsTests
func test_showMonthTokens_default_and_persist()

// UsageStoreTests
func test_reload_monthly_publishes() // stub scanMonthly → monthly が入る、nil → monthlyMissing == true
```

- [ ] **Step 2: `TEST` で失敗を確認**
- [ ] **Step 3: 実装** — `scan`: `FileManager.enumerator` で `*.jsonl` を再帰走査、`contentModificationDate < 月初` はスキップ。ファイルごとに `(size, mtime)` をキーに `[String: TokenCount]` をキャッシュ（変わっていれば読み直し）。全ファイルの辞書を合成（同じキーは1回）して合計。月が変わったらキャッシュを捨てる。ファイル全体を読む（月内のファイルのみなので許容）
- [ ] **Step 4: UI** — `MonthTileView`: `Month`（10pt semibold secondary）＋数字（SF Rounded Bold 15pt primary、`TokenFormatter.compact`、無い時 `–`）。縦バーは縦積み、横バーも縦積みで slot 内中央。ホバーで DetailView に英語3行（spec の文言）。`DockMenu` のゲージ項目の最後に `Month tokens` トグル
- [ ] **Step 5: `TEST` で成功を確認、アプリを起動して screencapture で右端を確認**
- [ ] **Step 6: Commit** — `feat: 今月の Claude トークン数`
