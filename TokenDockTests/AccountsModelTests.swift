import XCTest
import Combine
@testable import TokenDock

@MainActor
final class AccountsModelTests: XCTestCase {

    let base = Date(timeIntervalSince1970: 1_800_000_000)

    func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: UUID().uuidString)!
    }

    func gauge(_ id: GaugeID, now: Date) -> Gauge {
        Gauge(id: id, usedPercent: 10, resetsAt: now.addingTimeInterval(3600), updatedAt: now)
    }

    /// A fake `TickerToken` the test's fake ticker factory hands back, so
    /// tests can assert whether `AccountsModel` stopped (and later
    /// restarted) its repeating tick — without any real `Timer`.
    final class FakeTickerToken: TickerToken {
        private(set) var cancelled = false
        func cancel() { cancelled = true }
    }

    /// A box so test closures can read/write the "current time", poll
    /// call counts, and fingerprints without any real timers or
    /// network/keychain access.
    final class Box {
        var now: Date
        var claudeCalls = 0
        var codexCalls = 0
        var claudeResult: APIReadResult = (.corrupt, nil, nil)
        var codexResult: APIReadResult = (.corrupt, nil, nil)
        var launched: [LauncherCommand] = []
        var fingerprints: [Provider: String?] = [:]
        /// Every fake ticker `scheduleTicker` has handed out, in order.
        var tickers: [FakeTickerToken] = []
        /// Captured `fire` closures, same order as `tickers`.
        var fires: [() -> Void] = []

        init(now: Date) { self.now = now }
    }

    func makeModel(
        box: Box,
        disabled: Set<Provider> = [],
        tickInterval: TimeInterval = 5
    ) -> (AccountsModel, UsageStore, AppSettings) {
        let store = UsageStore(
            readClaude: { .corrupt },
            readCodex: { .corrupt },
            readClaudeAPI: { box.claudeCalls += 1; return box.claudeResult },
            readCodexAPI: { box.codexCalls += 1; return box.codexResult },
            scanMonthly: { (nil, 0) },
            scanCodexMonthly: { (nil, 0) }
        )
        let settings = AppSettings(defaults: makeDefaults(), loginItemStatus: { false })
        settings.disabledProviders = disabled

        let model = AccountsModel(
            store: store,
            settings: settings,
            launch: { command in box.launched.append(command); return true },
            credentialFingerprint: { box.fingerprints[$0] ?? nil },
            clock: { box.now },
            tickInterval: tickInterval,
            scheduleTicker: { _, fire in
                let fake = FakeTickerToken()
                box.tickers.append(fake)
                box.fires.append(fire)
                return fake
            }
        )
        return (model, store, settings)
    }

    // MARK: - login

    func test_login_launches_command_and_sets_waiting_phase() {
        let box = Box(now: base)
        let (model, _, _) = makeModel(box: box)

        model.login(.claude)

        XCTAssertEqual(box.launched, [.login(.claude)])
        XCTAssertEqual(model.phase[.claude], .waitingForLogin(since: base))
    }

    // MARK: - tick: no network while no credential fingerprint

    func test_tick_does_not_poll_while_fingerprint_stays_nil() async {
        let box = Box(now: base)
        let (model, _, _) = makeModel(box: box)

        model.login(.claude)
        box.now = base.addingTimeInterval(5)
        await model.tick()
        box.now = base.addingTimeInterval(10)
        await model.tick()

        XCTAssertEqual(box.claudeCalls, 0)
        XCTAssertEqual(model.phase[.claude], .waitingForLogin(since: base))
    }

    // MARK: - tick: fingerprint appears -> poll once -> connected -> justConnected

    func test_tick_polls_once_when_fingerprint_appears_and_becomes_justConnected_when_connected() async {
        let box = Box(now: base)
        box.claudeResult = (.gauges([gauge(.claude5h, now: base)]), nil, nil)
        let (model, _, _) = makeModel(box: box)

        model.login(.claude)
        box.fingerprints[.claude] = "present:1"
        box.now = base.addingTimeInterval(5)
        await model.tick()

        XCTAssertEqual(box.claudeCalls, 1)
        XCTAssertEqual(model.phase[.claude], .justConnected)

        // Staying the same value on later ticks must not trigger another poll.
        box.now = base.addingTimeInterval(6)
        await model.tick()
        XCTAssertEqual(box.claudeCalls, 1)
    }

    func test_tick_polls_once_but_keeps_waiting_when_not_yet_connected() async {
        let box = Box(now: base)
        box.claudeResult = (.missing("Claude Code にログインしてください"), nil, nil)
        let (model, _, _) = makeModel(box: box)

        model.login(.claude)
        box.fingerprints[.claude] = "present:1"
        box.now = base.addingTimeInterval(5)
        await model.tick()

        XCTAssertEqual(box.claudeCalls, 1)
        XCTAssertEqual(model.phase[.claude], .waitingForLogin(since: base))

        // Same fingerprint again -> no further poll this episode.
        box.now = base.addingTimeInterval(10)
        await model.tick()
        XCTAssertEqual(box.claudeCalls, 1)
    }

    func test_tick_polls_again_when_fingerprint_changes_to_a_new_distinct_value_while_waiting() async {
        let box = Box(now: base)
        box.claudeResult = (.missing("Claude Code にログインしてください"), nil, nil)
        let (model, _, _) = makeModel(box: box)

        model.login(.claude)
        box.fingerprints[.claude] = "present:1"
        box.now = base.addingTimeInterval(5)
        await model.tick()
        XCTAssertEqual(box.claudeCalls, 1)

        // Credentials were rewritten (e.g. token refreshed) -> a new,
        // never-seen fingerprint value -> poll again, once.
        box.claudeResult = (.gauges([gauge(.claude5h, now: base)]), nil, nil)
        box.fingerprints[.claude] = "present:2"
        box.now = base.addingTimeInterval(10)
        await model.tick()
        XCTAssertEqual(box.claudeCalls, 2)
        XCTAssertEqual(model.phase[.claude], .justConnected)

        // Repeating "present:2" doesn't poll a third time.
        box.now = base.addingTimeInterval(11)
        await model.tick()
        XCTAssertEqual(box.claudeCalls, 2)
    }

    func test_tick_does_not_repoll_a_fingerprint_value_already_seen_this_episode() async {
        let box = Box(now: base)
        box.claudeResult = (.missing("Claude Code にログインしてください"), nil, nil)
        let (model, _, _) = makeModel(box: box)

        // Starting fingerprint is "a" (seeded at login start), so the
        // first *change* is to "b".
        box.fingerprints[.claude] = "a"
        model.login(.claude)
        box.fingerprints[.claude] = "b"
        box.now = base.addingTimeInterval(5)
        await model.tick()
        XCTAssertEqual(box.claudeCalls, 1)

        // Flapping back to "a" (already seen: the login-start value) must
        // not poll again either.
        box.fingerprints[.claude] = "a"
        box.now = base.addingTimeInterval(10)
        await model.tick()
        XCTAssertEqual(box.claudeCalls, 1)
    }

    // MARK: - justConnected -> idle after 3s

    func test_justConnected_becomes_idle_after_three_seconds() async {
        let box = Box(now: base)
        box.codexResult = (.gauges([gauge(.codexPrimary, now: base)]), nil, nil)
        let (model, _, _) = makeModel(box: box)

        model.login(.codex)
        box.fingerprints[.codex] = "mtime:1|tokens:true"
        box.now = base.addingTimeInterval(5)
        await model.tick()
        XCTAssertEqual(model.phase[.codex], .justConnected)

        box.now = base.addingTimeInterval(5 + 2)
        await model.tick()
        XCTAssertEqual(model.phase[.codex], .justConnected, "still under 3s since justConnected")

        box.now = base.addingTimeInterval(5 + 3)
        await model.tick()
        XCTAssertEqual(model.phase[.codex], .idle)
    }

    // MARK: - timeout after 5 minutes

    func test_tick_times_out_after_five_minutes_without_a_fingerprint_change() async {
        let box = Box(now: base)
        let (model, _, _) = makeModel(box: box)

        model.login(.claude)
        box.now = base.addingTimeInterval(299)
        await model.tick()
        XCTAssertEqual(model.phase[.claude], .waitingForLogin(since: base))

        box.now = base.addingTimeInterval(300)
        await model.tick()
        XCTAssertEqual(model.phase[.claude], .loginTimedOut)
        XCTAssertEqual(box.claudeCalls, 0, "fingerprint never changed, so never polled")
    }

    // MARK: - disconnect / reconnect

    func test_disconnect_adds_provider_to_disabledProviders() {
        let box = Box(now: base)
        let (model, _, settings) = makeModel(box: box)

        model.disconnect(.codex)

        XCTAssertTrue(settings.disabledProviders.contains(.codex))
        XCTAssertTrue(model.isDisabled(.codex))
        XCTAssertFalse(model.isDisabled(.claude))
    }

    func test_disconnect_while_waitingForLogin_stops_the_wait() {
        let box = Box(now: base)
        let (model, _, _) = makeModel(box: box)

        model.login(.claude)
        XCTAssertEqual(model.phase[.claude], .waitingForLogin(since: base))

        model.disconnect(.claude)

        XCTAssertEqual(model.phase[.claude], .idle)
    }

    func test_disconnect_while_justConnected_stops_it_too() async {
        let box = Box(now: base)
        box.codexResult = (.gauges([gauge(.codexPrimary, now: base)]), nil, nil)
        let (model, _, _) = makeModel(box: box)

        model.login(.codex)
        box.fingerprints[.codex] = "mtime:1|tokens:true"
        box.now = base.addingTimeInterval(5)
        await model.tick()
        XCTAssertEqual(model.phase[.codex], .justConnected)

        model.disconnect(.codex)

        XCTAssertEqual(model.phase[.codex], .idle)
    }

    func test_reconnect_removes_from_disabledProviders_and_repolls_immediately() async {
        let box = Box(now: base)
        box.codexResult = (.gauges([gauge(.codexPrimary, now: base)]), nil, nil)
        let (model, store, settings) = makeModel(box: box, disabled: [.codex])

        XCTAssertTrue(settings.disabledProviders.contains(.codex))

        model.reconnect(.codex)

        XCTAssertFalse(settings.disabledProviders.contains(.codex))

        // `reconnect` fires the follow-up poll on a detached Task; give it
        // a turn to run instead of asserting synchronously.
        for _ in 0..<50 where box.codexCalls == 0 {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 2_000_000)
        }

        XCTAssertEqual(box.codexCalls, 1)
        XCTAssertEqual(store.codexConnection, .connected)
    }

    // MARK: - logoutCLI

    func test_logoutCLI_launches_logout_command_and_does_not_touch_disabledProviders() {
        let box = Box(now: base)
        let (model, _, settings) = makeModel(box: box)

        model.logoutCLI(.claude)

        XCTAssertEqual(box.launched, [.logout(.claude)])
        XCTAssertTrue(settings.disabledProviders.isEmpty)
        XCTAssertFalse(model.isDisabled(.claude))
    }

    // MARK: - status

    func test_status_reflects_store_connection_state() async {
        let box = Box(now: base)
        box.claudeResult = (.gauges([gauge(.claude5h, now: base)]), nil, nil)
        let (model, store, _) = makeModel(box: box)

        XCTAssertEqual(model.status(for: .claude), .checking)

        await store.pollClaudeAPI()

        XCTAssertEqual(model.status(for: .claude), .connected)
    }

    // MARK: - ticker lifecycle (no real Timer; everything via the fake)

    func test_ticker_is_created_on_login() {
        let box = Box(now: base)
        let (model, _, _) = makeModel(box: box)

        XCTAssertEqual(box.tickers.count, 0)

        model.login(.claude)

        XCTAssertEqual(box.tickers.count, 1)
        XCTAssertFalse(box.tickers[0].cancelled)
    }

    func test_ticker_is_not_recreated_while_already_running() {
        let box = Box(now: base)
        let (model, _, _) = makeModel(box: box)

        model.login(.claude)
        model.login(.codex)

        XCTAssertEqual(box.tickers.count, 1, "one provider already waiting -> the existing ticker is reused")
    }

    func test_ticker_stops_once_all_providers_settle() async {
        let box = Box(now: base)
        let (model, _, _) = makeModel(box: box)

        model.login(.claude)
        box.now = base.addingTimeInterval(300)
        await model.tick()

        XCTAssertEqual(model.phase[.claude], .loginTimedOut)
        XCTAssertEqual(box.tickers.count, 1)
        XCTAssertTrue(box.tickers[0].cancelled, "no provider is waiting/justConnected anymore -> ticker stops")
    }

    func test_ticker_restarts_on_the_next_login_after_stopping() async {
        let box = Box(now: base)
        let (model, _, _) = makeModel(box: box)

        model.login(.claude)
        box.now = base.addingTimeInterval(300)
        await model.tick()
        XCTAssertTrue(box.tickers[0].cancelled)

        model.login(.claude)

        XCTAssertEqual(box.tickers.count, 2, "a fresh ticker is scheduled")
        XCTAssertFalse(box.tickers[1].cancelled)
    }

    func test_ticker_keeps_running_while_one_provider_is_still_justConnected() async {
        let box = Box(now: base)
        box.codexResult = (.gauges([gauge(.codexPrimary, now: base)]), nil, nil)
        let (model, _, _) = makeModel(box: box)

        model.login(.codex)
        box.fingerprints[.codex] = "mtime:1|tokens:true"
        box.now = base.addingTimeInterval(5)
        await model.tick()
        XCTAssertEqual(model.phase[.codex], .justConnected)
        XCTAssertFalse(box.tickers[0].cancelled, "justConnected still needs its idle-after-3s tick")
    }
}
