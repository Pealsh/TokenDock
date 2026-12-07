import XCTest
import Combine
@testable import TokenDock

@MainActor
final class UsageStoreTests: XCTestCase {

    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func gauge(_ id: GaugeID) -> Gauge {
        Gauge(id: id, usedPercent: 10, resetsAt: now.addingTimeInterval(3600), updatedAt: now)
    }

    func test_merge_ok() {
        let claude: ReadResult = .gauges([gauge(.claude5h), gauge(.claudeWeek)])
        let codex: ReadResult = .gauges([gauge(.codexPrimary)])

        let result = UsageStore.merge(previous: [:], claude: claude, codex: codex)

        XCTAssertEqual(result.count, 3)
        XCTAssertNotNil(result[.claude5h]?.gauge)
        XCTAssertNotNil(result[.claudeWeek]?.gauge)
        XCTAssertNotNil(result[.codexPrimary]?.gauge)
    }

    func test_merge_missing_sets_message() {
        let claude: ReadResult = .missing("ダメ")
        let codex: ReadResult = .gauges([])

        let result = UsageStore.merge(previous: [:], claude: claude, codex: codex)

        XCTAssertNil(result[.claude5h]?.gauge)
        XCTAssertEqual(result[.claude5h]?.message, "ダメ")
        XCTAssertNil(result[.claudeWeek]?.gauge)
        XCTAssertEqual(result[.claudeWeek]?.message, "ダメ")
    }

    func test_merge_corrupt_keeps_previous() {
        let previous: [GaugeID: GaugeSlot] = [
            .claude5h: GaugeSlot(id: .claude5h, gauge: gauge(.claude5h), message: nil)
        ]

        let result = UsageStore.merge(previous: previous, claude: .corrupt, codex: .gauges([]))

        XCTAssertEqual(result[.claude5h], previous[.claude5h])
    }

    func test_merge_secondary_disappears() {
        let previous: [GaugeID: GaugeSlot] = [
            .codexSecondary: GaugeSlot(id: .codexSecondary, gauge: gauge(.codexSecondary), message: nil)
        ]

        let result = UsageStore.merge(previous: previous, claude: .gauges([]), codex: .gauges([gauge(.codexPrimary)]))

        XCTAssertNil(result[.codexSecondary])
        XCTAssertNotNil(result[.codexPrimary])
    }

    func test_merge_codex_missing_removes_secondary_and_grays_primary() {
        let previous: [GaugeID: GaugeSlot] = [
            .codexPrimary: GaugeSlot(id: .codexPrimary, gauge: gauge(.codexPrimary), message: nil),
            .codexSecondary: GaugeSlot(id: .codexSecondary, gauge: gauge(.codexSecondary), message: nil)
        ]

        let result = UsageStore.merge(previous: previous, claude: .gauges([]), codex: .missing("起動して"))

        XCTAssertNil(result[.codexSecondary])
        XCTAssertNil(result[.codexPrimary]?.gauge)
        XCTAssertEqual(result[.codexPrimary]?.message, "起動して")
    }

    func test_visible_filters_and_orders() {
        let slots: [GaugeID: GaugeSlot] = [
            .claude5h: GaugeSlot(id: .claude5h, gauge: gauge(.claude5h), message: nil),
            .codexPrimary: GaugeSlot(id: .codexPrimary, gauge: gauge(.codexPrimary), message: nil),
            .claudeWeek: GaugeSlot(id: .claudeWeek, gauge: gauge(.claudeWeek), message: nil)
        ]

        let visible = UsageStore.visible(slots, enabled: [.codexPrimary, .claude5h])

        XCTAssertEqual(visible.map(\.id), [.claude5h, .codexPrimary])
    }

    func test_reload_populates_slots_from_stub_readers() async {
        let claudeGauges = [gauge(.claude5h), gauge(.claudeWeek)]
        let codexGauges = [gauge(.codexPrimary)]
        let store = UsageStore(
            readClaude: { .gauges(claudeGauges) },
            readCodex: { .gauges(codexGauges) }
        )

        await store.reload()

        XCTAssertEqual(store.slots.count, 3)
        XCTAssertNotNil(store.slots[.claude5h]?.gauge)
        XCTAssertNotNil(store.slots[.codexPrimary]?.gauge)
    }

    func test_reload_monthly_publishes() async {
        let usage = MonthlyUsage(tokens: TokenCount(input: 1, output: 2, cacheCreation: 3, cacheRead: 4), updatedAt: now)
        let codexUsage = CodexMonthlyUsage(tokens: CodexTokenCount(input: 5, cached: 2, output: 1, total: 6), updatedAt: now)
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            scanMonthly: { (usage, 1) },
            scanCodexMonthly: { (codexUsage, 1) }
        )

        await store.reloadMonthly()

        XCTAssertEqual(store.claudeMonthly, usage)
        XCTAssertEqual(store.claudeMonthlyMissing, false)
        XCTAssertEqual(store.codexMonthly, codexUsage)
        XCTAssertEqual(store.codexMonthlyMissing, false)
    }

    func test_reload_monthly_missing_sets_flag() async {
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            scanMonthly: { (nil, 0) },
            scanCodexMonthly: { (nil, 0) }
        )

        await store.reloadMonthly()

        XCTAssertNil(store.claudeMonthly)
        XCTAssertEqual(store.claudeMonthlyMissing, true)
        XCTAssertNil(store.codexMonthly)
        XCTAssertEqual(store.codexMonthlyMissing, true)
    }

    // MARK: - effectiveClaude (API vs. statusline-file priority)

    func test_effectiveClaude_api_gauges_wins_over_file() {
        let apiGauges: ReadResult = .gauges([gauge(.claude5h)])
        let fileGauges: ReadResult = .gauges([gauge(.claudeWeek)])

        let result = UsageStore.effective(api: apiGauges, file: fileGauges)

        XCTAssertEqual(result, apiGauges)
    }

    func test_effectiveClaude_api_corrupt_file_gauges_uses_file() {
        let fileGauges: ReadResult = .gauges([gauge(.claude5h)])

        let result = UsageStore.effective(api: .corrupt, file: fileGauges)

        XCTAssertEqual(result, fileGauges)
    }

    func test_effectiveClaude_api_missing_file_missing_uses_api_message() {
        let result = UsageStore.effective(api: .missing("APIメッセージ"), file: .missing("ファイルメッセージ"))

        XCTAssertEqual(result, .missing("APIメッセージ"))
    }

    // MARK: - merge corrupt placeholders

    func test_merge_corrupt_without_previous_shows_placeholders() {
        let result = UsageStore.merge(previous: [:], claude: .corrupt, codex: .corrupt)

        XCTAssertEqual(result[.claude5h], GaugeSlot(id: .claude5h, gauge: nil, message: "データを取得中です"))
        XCTAssertEqual(result[.claudeWeek], GaugeSlot(id: .claudeWeek, gauge: nil, message: "データを取得中です"))
        XCTAssertEqual(result[.codexPrimary], GaugeSlot(id: .codexPrimary, gauge: nil, message: "Codex を1回起動してください"))
    }

    func test_merge_corrupt_with_previous_keeps_previous_exactly() {
        let previous: [GaugeID: GaugeSlot] = [
            .claude5h: GaugeSlot(id: .claude5h, gauge: gauge(.claude5h), message: nil),
            .claudeWeek: GaugeSlot(id: .claudeWeek, gauge: gauge(.claudeWeek), message: nil),
            .codexPrimary: GaugeSlot(id: .codexPrimary, gauge: gauge(.codexPrimary), message: nil)
        ]

        let result = UsageStore.merge(previous: previous, claude: .corrupt, codex: .corrupt)

        XCTAssertEqual(result[.claude5h], previous[.claude5h])
        XCTAssertEqual(result[.claudeWeek], previous[.claudeWeek])
        XCTAssertEqual(result[.codexPrimary], previous[.codexPrimary])
    }

    // MARK: - API integration into the store

    func test_pollClaudeAPI_uses_api_result_over_file() async {
        let now = self.now
        let fileGauge = Gauge(id: .claude5h, usedPercent: 10, resetsAt: now.addingTimeInterval(3600), updatedAt: now)
        let apiGauge = Gauge(id: .claude5h, usedPercent: 55, resetsAt: now.addingTimeInterval(3600), updatedAt: now)
        let store = UsageStore(
            readClaude: { .gauges([fileGauge]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: { (.gauges([apiGauge]), nil, nil) },
            scanMonthly: { (nil, 0) }
        )

        await store.reload()
        await store.pollClaudeAPI()

        XCTAssertEqual(store.slots[.claude5h]?.gauge?.usedPercent, 55)
    }

    func test_pollCodexAPI_uses_api_result_over_log() async {
        let now = self.now
        let logGauge = Gauge(id: .codexPrimary, usedPercent: 10, resetsAt: now.addingTimeInterval(3600), updatedAt: now)
        let apiGauge = Gauge(id: .codexPrimary, usedPercent: 42, resetsAt: now.addingTimeInterval(3600), updatedAt: now)
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([logGauge]) },
            readCodexAPI: { (.gauges([apiGauge]), nil, nil) },
            scanMonthly: { (nil, 0) }
        )

        await store.reload()
        await store.pollCodexAPI()

        XCTAssertEqual(store.slots[.codexPrimary]?.gauge?.usedPercent, 42)
    }

    func test_pollCodexAPI_falls_back_to_log_when_api_corrupt() async {
        let now = self.now
        let logGauge = Gauge(id: .codexPrimary, usedPercent: 10, resetsAt: now.addingTimeInterval(3600), updatedAt: now)
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([logGauge]) },
            readCodexAPI: { (.corrupt, nil, nil) },
            scanMonthly: { (nil, 0) }
        )

        await store.reload()
        await store.pollCodexAPI()

        XCTAssertEqual(store.slots[.codexPrimary]?.gauge?.usedPercent, 10)
    }

    // MARK: - connection state

    func test_connection_state_connected_after_gauges() async {
        let claudeGauge = gauge(.claude5h)
        let codexGauge = gauge(.codexPrimary)
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: { (.gauges([claudeGauge]), nil, nil) },
            readCodexAPI: { (.gauges([codexGauge]), nil, nil) },
            scanMonthly: { (nil, 0) }
        )

        await store.pollClaudeAPI()
        await store.pollCodexAPI()

        XCTAssertEqual(store.claudeConnection, .connected)
        XCTAssertEqual(store.codexConnection, .connected)
    }

    func test_connection_state_notLoggedIn_on_missing() async {
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: { (.missing("x"), nil, nil) },
            readCodexAPI: { (.missing("y"), nil, nil) },
            scanMonthly: { (nil, 0) }
        )

        await store.pollClaudeAPI()
        await store.pollCodexAPI()

        XCTAssertEqual(store.claudeConnection, .notLoggedIn)
        XCTAssertEqual(store.codexConnection, .notLoggedIn)
    }

    func test_connection_state_claude_keychainDenied_on_matching_backoff() async {
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: { (.corrupt, ClaudeUsageAPIReader.keychainFailureBackoff, .keychainDenied) },
            scanMonthly: { (nil, 0) }
        )

        await store.pollClaudeAPI()

        XCTAssertEqual(store.claudeConnection, .keychainDenied)
    }

    func test_connection_state_claude_long_backoff_without_keychain_failure_is_error() async {
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: { (.corrupt, 1800, .http(429)) },
            scanMonthly: { (nil, 0) }
        )

        await store.pollClaudeAPI()

        // Denial is never inferred from the backoff length any more.
        XCTAssertEqual(store.claudeConnection, .error(.http(429)))
    }

    // MARK: - claudeApiSkipUntil / codexApiSkipUntil (read-only, for the menu's 429 countdown)

    func test_claudeApiSkipUntil_reflects_retryAfter_from_poll() async {
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: { (.corrupt, 300, .http(429)) },
            scanMonthly: { (nil, 0) }
        )
        XCTAssertNil(store.claudeApiSkipUntil)

        await store.pollClaudeAPI()

        XCTAssertNotNil(store.claudeApiSkipUntil)
    }

    func test_codexApiSkipUntil_reflects_retryAfter_from_poll() async {
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readCodexAPI: { (.corrupt, 300, .http(429)) },
            scanMonthly: { (nil, 0) }
        )
        XCTAssertNil(store.codexApiSkipUntil)

        await store.pollCodexAPI()

        XCTAssertNotNil(store.codexApiSkipUntil)
    }

    // MARK: - retryClaudeNow

    func test_first_launch_defers_all_claude_api_reads_until_connect() async {
        let calls = Counter()
        let store = UsageStore(
            readClaude: { .corrupt },
            readCodex: { .corrupt },
            readClaudeAPI: { calls.increment(); return (.corrupt, nil, .network) },
            readCodexAPI: { (.corrupt, nil, .network) },
            scanMonthly: { (nil, 0) },
            scanCodexMonthly: { (nil, 0) }
        )
        store.start(deferClaude: true)

        await store.pollClaudeAPI()
        XCTAssertEqual(calls.value, 0)

        await store.retryClaudeNow()
        XCTAssertEqual(calls.value, 1)
    }

    func test_retryClaudeNow_clears_backoff_and_polls_when_60s_since_last_request() async {
        let calls = Counter()
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: { calls.increment(); return (.corrupt, 1800, .keychainDenied) },
            scanMonthly: { (nil, 0) }
        )
        await store.pollClaudeAPI()
        await store.pollClaudeAPI() // inside the 30-min backoff: skipped
        XCTAssertEqual(calls.value, 1)

        // 60s have passed since the last request: the retry item bypasses
        // the backoff.
        await store.retryClaudeNow(now: Date().addingTimeInterval(60))

        XCTAssertEqual(calls.value, 2)
    }

    func test_retryClaudeNow_ignored_within_60s_of_last_request() async {
        let calls = Counter()
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: { calls.increment(); return (.corrupt, 1800, .keychainDenied) },
            scanMonthly: { (nil, 0) }
        )
        await store.pollClaudeAPI()
        XCTAssertEqual(calls.value, 1)

        // Repeated clicks within 60s of the last request must not hammer
        // the API: the retry is ignored, not just backoff-respecting.
        await store.retryClaudeNow(now: Date().addingTimeInterval(30))

        XCTAssertEqual(calls.value, 1)
    }

    // MARK: - 429 exponential backoff

    func test_manual_claude_retry_respects_429_backoff() async {
        let calls = Counter()
        let store = UsageStore(
            readClaude: { .corrupt },
            readClaudeAPI: { calls.increment(); return (.corrupt, 300, .http(429)) }
        )
        await store.pollClaudeAPI()
        await store.retryClaudeNow(now: Date().addingTimeInterval(90))
        XCTAssertEqual(calls.value, 1)
    }

    func test_claude_consecutive_429s_produce_doubling_backoff_capped_at_3600() async {
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: { (.corrupt, nil, .http(429)) },
            scanMonthly: { (nil, 0) }
        )

        var observedWaits: [TimeInterval] = []
        for _ in 1...6 {
            await store.pollClaudeAPI(now: store.claudeApiSkipUntil ?? Date())
            guard let skipUntil = store.claudeApiSkipUntil else {
                XCTFail("expected an active backoff after a 429")
                return
            }
            observedWaits.append(skipUntil.timeIntervalSince(Date()))
        }

        // 300, 600, 1200, 2400, 3600, 3600 (capped)
        let expected: [TimeInterval] = [300, 600, 1200, 2400, 3600, 3600]
        for (observed, expectedWait) in zip(observedWaits, expected) {
            XCTAssertEqual(observed, expectedWait, accuracy: 2)
        }
    }

    func test_claude_429_retryAfter_larger_than_base_wins() async {
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: { (.corrupt, 5000, .http(429)) }, // larger than the 300s base for the 1st 429
            scanMonthly: { (nil, 0) }
        )

        await store.pollClaudeAPI()

        guard let skipUntil = store.claudeApiSkipUntil else {
            return XCTFail("expected an active backoff")
        }
        XCTAssertEqual(skipUntil.timeIntervalSince(Date()), 5000, accuracy: 5)
    }

    func test_claude_200_resets_429_counter() async {
        let succeeding = Counter()
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: {
                succeeding.increment()
                if succeeding.value == 3 { return (.gauges([]), nil, nil) }
                return (.corrupt, nil, .http(429))
            },
            scanMonthly: { (nil, 0) }
        )

        for _ in 1...3 {
            await store.pollClaudeAPI(now: store.claudeApiSkipUntil ?? Date())
        }
        XCTAssertNil(store.claudeApiSkipUntil)

        await store.pollClaudeAPI()
        let deadline = try? XCTUnwrap(store.claudeApiSkipUntil)
        XCTAssertEqual(deadline?.timeIntervalSince(Date()) ?? 0, 300, accuracy: 5)
    }

    func test_codex_consecutive_429s_use_same_backoff_formula() async {
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readCodexAPI: { (.corrupt, nil, .http(429)) },
            scanMonthly: { (nil, 0) }
        )

        await store.pollCodexAPI()
        XCTAssertEqual(store.codexApiSkipUntil!.timeIntervalSince(Date()), 300, accuracy: 5)
    }

    // MARK: - pollAPIsIfStale respects each provider's own interval

    func test_pollAPIsIfStale_claude_waits_for_300s_codex_for_60s() async {
        let claudeCalled = Counter()
        let codexCalled = Counter()
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: { claudeCalled.increment(); return (.gauges([]), nil, nil) },
            readCodexAPI: { codexCalled.increment(); return (.gauges([]), nil, nil) },
            scanMonthly: { (nil, 0) }
        )

        await store.pollClaudeAPI()
        await store.pollCodexAPI()
        XCTAssertEqual(claudeCalled.value, 1)
        XCTAssertEqual(codexCalled.value, 1)

        // 100s later: Codex is stale (>=60s) but Claude is not (<300s).
        store.pollAPIsIfStale(now: Date().addingTimeInterval(100))
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(claudeCalled.value, 1)
        XCTAssertEqual(codexCalled.value, 2)

        // 300s later: both are stale now.
        store.pollAPIsIfStale(now: Date().addingTimeInterval(300))
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(claudeCalled.value, 2)
        XCTAssertEqual(codexCalled.value, 3)
    }

    func test_pollAPIsIfStale_never_bypasses_an_active_claude_backoff() async {
        let claudeCalled = Counter()
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: { claudeCalled.increment(); return (.corrupt, nil, .http(429)) },
            readCodexAPI: { (.gauges([]), nil, nil) },
            scanMonthly: { (nil, 0) }
        )

        await store.pollClaudeAPI() // sets a 300s backoff
        XCTAssertEqual(claudeCalled.value, 1)

        // Even though 300s have passed since the last poll attempt, the
        // 429 backoff itself is still active and must not be bypassed by
        // the stale re-poll.
        store.pollAPIsIfStale(now: Date().addingTimeInterval(300))
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(claudeCalled.value, 1)
    }

    func test_connection_state_codex_error_on_any_corrupt() async {
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readCodexAPI: { (.corrupt, 1800, .unreadable) },
            scanMonthly: { (nil, 0) }
        )

        await store.pollCodexAPI()

        // Codex has no Keychain step: any corrupt result is a generic
        // error, never "keychainDenied".
        XCTAssertEqual(store.codexConnection, .error(.unreadable))
    }

    // MARK: - pollAPIsIfStale

    func test_pollAPIsIfStale_polls_both_when_never_polled() async {
        let claudeCalled = Counter()
        let codexCalled = Counter()
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: { claudeCalled.increment(); return (.gauges([]), nil, nil) },
            readCodexAPI: { codexCalled.increment(); return (.gauges([]), nil, nil) },
            scanMonthly: { (nil, 0) }
        )

        store.pollAPIsIfStale()
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(claudeCalled.value, 1)
        XCTAssertEqual(codexCalled.value, 1)
    }

    func test_pollAPIsIfStale_skips_fresh_polls() async {
        let claudeCalled = Counter()
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: { claudeCalled.increment(); return (.gauges([]), nil, nil) },
            readCodexAPI: { (.gauges([]), nil, nil) },
            scanMonthly: { (nil, 0) }
        )

        await store.pollClaudeAPI()
        XCTAssertEqual(claudeCalled.value, 1)

        store.pollAPIsIfStale()
        try? await Task.sleep(nanoseconds: 50_000_000)

        // Just polled: still fresh, so pollAPIsIfStale shouldn't poll again.
        XCTAssertEqual(claudeCalled.value, 1)
    }

    // MARK: - publish only on change

    /// Counts `objectWillChange` emissions while `body` runs.
    func emissions(of store: UsageStore, during body: () async -> Void) async -> Int {
        var count = 0
        let cancellable = store.objectWillChange.sink { _ in count += 1 }
        await body()
        cancellable.cancel()
        return count
    }

    func test_noop_reload_does_not_emit() async {
        let gauges = [gauge(.claude5h), gauge(.claudeWeek)]
        let store = UsageStore(
            readClaude: { .gauges(gauges) },
            readCodex: { .missing("x") },
            scanMonthly: { (nil, 0) }
        )
        await store.reload()

        let count = await emissions(of: store) { await store.reload() }

        XCTAssertEqual(count, 0)
    }

    func test_changed_reload_emits() async {
        let flip = Counter()
        let a = gauge(.claude5h)
        let b = Gauge(id: .claude5h, usedPercent: 99, resetsAt: now.addingTimeInterval(3600), updatedAt: now)
        let store = UsageStore(
            readClaude: { flip.increment(); return .gauges([flip.value == 1 ? a : b]) },
            readCodex: { .missing("x") },
            scanMonthly: { (nil, 0) }
        )
        await store.reload()

        let count = await emissions(of: store) { await store.reload() }

        XCTAssertGreaterThan(count, 0)
    }

    func test_noop_reloadMonthly_does_not_emit() async {
        let usage = MonthlyUsage(tokens: TokenCount(input: 1, output: 2, cacheCreation: 3, cacheRead: 4), updatedAt: now)
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            scanMonthly: { (usage, 1) },
            scanCodexMonthly: { (nil, 0) }
        )
        await store.reloadMonthly()

        let count = await emissions(of: store) { await store.reloadMonthly() }

        XCTAssertEqual(count, 0)
    }

    func test_noop_api_polls_do_not_emit() async {
        let claudeGauge = gauge(.claude5h)
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: { (.gauges([claudeGauge]), nil, nil) },
            readCodexAPI: { (.missing("y"), nil, nil) },
            scanMonthly: { (nil, 0) }
        )
        await store.pollClaudeAPI()
        await store.pollCodexAPI()

        let count = await emissions(of: store) {
            await store.pollClaudeAPI()
            await store.pollCodexAPI()
        }

        XCTAssertEqual(count, 0)
    }

    // MARK: - fallback file reads only when needed

    func test_reload_skips_file_reads_while_api_has_data() async {
        let claudeFileReads = Counter()
        let codexFileReads = Counter()
        let claudeGauge = gauge(.claude5h)
        let codexGauge = gauge(.codexPrimary)
        let store = UsageStore(
            readClaude: { claudeFileReads.increment(); return .gauges([]) },
            readCodex: { codexFileReads.increment(); return .gauges([]) },
            readClaudeAPI: { (.gauges([claudeGauge]), nil, nil) },
            readCodexAPI: { (.gauges([codexGauge]), nil, nil) },
            scanMonthly: { (nil, 0) }
        )
        await store.pollClaudeAPI()
        await store.pollCodexAPI()

        await store.reload()

        XCTAssertEqual(claudeFileReads.value, 0)
        XCTAssertEqual(codexFileReads.value, 0)
    }

    func test_api_failure_after_skipped_reloads_falls_back_to_fresh_file_read() async {
        let apiOK = Counter() // value 0 → API ok, then flipped to failing
        let fileGauge = Gauge(id: .claude5h, usedPercent: 77, resetsAt: now.addingTimeInterval(3600), updatedAt: now)
        let apiGauge = gauge(.claude5h)
        let store = UsageStore(
            readClaude: { .gauges([fileGauge]) },
            readCodex: { .missing("x") },
            readClaudeAPI: { apiOK.value == 0 ? (.gauges([apiGauge]), nil, nil) : (.corrupt, nil, .network) },
            scanMonthly: { (nil, 0) }
        )
        await store.pollClaudeAPI()
        await store.reload() // skipped for Claude: API has data
        XCTAssertEqual(store.slots[.claude5h]?.gauge?.usedPercent, 10)

        apiOK.increment()
        await store.pollClaudeAPI()

        XCTAssertEqual(store.slots[.claude5h]?.gauge?.usedPercent, 77)
    }

    // MARK: - disabledProviders (2026-12-07)

    func test_disabled_claude_does_not_poll_read_or_scan() async {
        let apiCalls = Counter()
        let fileCalls = Counter()
        let scanCalls = Counter()
        let claudeGauge = gauge(.claude5h)
        let store = UsageStore(
            readClaude: { fileCalls.increment(); return .gauges([claudeGauge]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: { apiCalls.increment(); return (.gauges([claudeGauge]), nil, nil) },
            scanMonthly: { scanCalls.increment(); return (nil, 0) },
            scanCodexMonthly: { (nil, 0) }
        )
        store.setDisabledProviders([.claude])

        await store.reload()
        await store.pollClaudeAPI()
        await store.reloadMonthly()

        XCTAssertEqual(apiCalls.value, 0)
        XCTAssertEqual(fileCalls.value, 0)
        XCTAssertEqual(scanCalls.value, 0)
    }

    func test_disabled_claude_removes_gauge_slots() async {
        let claude5h = gauge(.claude5h)
        let claudeWeek = gauge(.claudeWeek)
        let store = UsageStore(
            readClaude: { .gauges([claude5h, claudeWeek]) },
            readCodex: { .gauges([]) },
            scanMonthly: { (nil, 0) }
        )
        await store.reload()
        XCTAssertNotNil(store.slots[.claude5h])
        XCTAssertNotNil(store.slots[.claudeWeek])

        store.setDisabledProviders([.claude])

        await store.reload()
        XCTAssertNil(store.slots[.claude5h])
        XCTAssertNil(store.slots[.claudeWeek])
    }

    func test_disabled_codex_does_not_poll_read_or_scan() async {
        let apiCalls = Counter()
        let fileCalls = Counter()
        let scanCalls = Counter()
        let codexGauge = gauge(.codexPrimary)
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { fileCalls.increment(); return .gauges([codexGauge]) },
            readCodexAPI: { apiCalls.increment(); return (.gauges([codexGauge]), nil, nil) },
            scanMonthly: { (nil, 0) },
            scanCodexMonthly: { scanCalls.increment(); return (nil, 0) }
        )
        store.setDisabledProviders([.codex])

        await store.reload()
        await store.pollCodexAPI()
        await store.reloadMonthly()

        XCTAssertEqual(apiCalls.value, 0)
        XCTAssertEqual(fileCalls.value, 0)
        XCTAssertEqual(scanCalls.value, 0)
    }

    func test_disabled_codex_removes_gauge_slots() async {
        let codexPrimary = gauge(.codexPrimary)
        let codexSecondary = gauge(.codexSecondary)
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([codexPrimary, codexSecondary]) },
            scanMonthly: { (nil, 0) }
        )
        await store.reload()
        XCTAssertNotNil(store.slots[.codexPrimary])

        store.setDisabledProviders([.codex])

        XCTAssertNil(store.slots[.codexPrimary])
        XCTAssertNil(store.slots[.codexSecondary])
    }

    func test_reenabling_claude_fetches_on_next_poll() async {
        let apiCalls = Counter()
        let claudeGauge = gauge(.claude5h)
        let store = UsageStore(
            readClaude: { .gauges([]) },
            readCodex: { .gauges([]) },
            readClaudeAPI: { apiCalls.increment(); return (.gauges([claudeGauge]), nil, nil) },
            scanMonthly: { (nil, 0) }
        )
        store.setDisabledProviders([.claude])
        await store.pollClaudeAPI()
        XCTAssertEqual(apiCalls.value, 0)

        store.setDisabledProviders([])
        await store.pollClaudeAPI()

        XCTAssertEqual(apiCalls.value, 1)
        XCTAssertNotNil(store.slots[.claude5h])
    }

    func test_tick_with_same_now_does_not_emit() async {
        let store = UsageStore(readClaude: { .gauges([]) }, readCodex: { .gauges([]) }, scanMonthly: { (nil, 0) })
        store.tick(now: now)

        let sameCount = await emissions(of: store) { store.tick(now: self.now) }
        let laterCount = await emissions(of: store) { store.tick(now: self.now.addingTimeInterval(60)) }

        XCTAssertEqual(sameCount, 0)
        XCTAssertEqual(laterCount, 1)
    }
}

/// A tiny `@MainActor`-free mutable counter for closures captured by
/// `@Sendable` test doubles.
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = 0
    var value: Int { lock.withLock { _value } }
    func increment() { lock.withLock { _value += 1 } }
}

private extension NSLock {
    func withLock<T>(_ body: () -> T) -> T {
        lock(); defer { unlock() }
        return body()
    }
}
