import Foundation

struct GaugeSlot: Equatable {
    let id: GaugeID
    let gauge: Gauge?
    let message: String?
}

extension GaugeSlot {
    /// The window length to label: from the gauge's own data when present,
    /// else the gauge id's fixed length (Claude only; Codex has none until
    /// data arrives).
    var windowSeconds: TimeInterval? {
        gauge?.windowSeconds ?? id.fixedWindowSeconds
    }

    /// "5h" / "Week" / "30d" / etc., falling back to `id.label` when the
    /// window length isn't known yet (no gauge data at all for Codex).
    var windowLabelText: String {
        windowSeconds.map(WindowName.label(seconds:)) ?? id.label
    }

    /// "Claude 5h" / "Codex 30d" etc., used as the detail popover's title.
    var detailTitle: String {
        "\(id.provider.displayName) \(windowLabelText)"
    }
}

@MainActor
final class UsageStore: ObservableObject {
    @Published private(set) var slots: [GaugeID: GaugeSlot] = [:]
    @Published private(set) var now: Date = Date()
    @Published private(set) var claudeMonthly: MonthlyUsage?
    @Published private(set) var claudeMonthlyMissing: Bool = false
    @Published private(set) var codexMonthly: CodexMonthlyUsage?
    @Published private(set) var codexMonthlyMissing: Bool = false
    @Published private(set) var claudeConnection: ConnectionState = .checking
    @Published private(set) var codexConnection: ConnectionState = .checking

    private var lastClaudeAPIPollAt: Date?
    private var lastCodexAPIPollAt: Date?

    /// Services the user disconnected (2026-12-07 切断 addition): no API
    /// poll, no file/log read, no monthly scan runs for a disabled
    /// provider, and its gauge slots are removed the moment it's
    /// disabled. Set via `setDisabledProviders`, normally mirrored from
    /// `AppSettings.disabledProviders`.
    private var disabledProviders: Set<Provider> = []

    private let readClaude: @Sendable () -> ReadResult
    private let readCodex: @Sendable () -> ReadResult
    private let readClaudeAPI: @Sendable () async -> APIReadResult
    private let readCodexAPI: @Sendable () async -> APIReadResult
    private let scanClaudeMonthly: @Sendable () -> (usage: MonthlyUsage?, bytesRead: Int)
    private let scanCodexMonthly: @Sendable () -> (usage: CodexMonthlyUsage?, bytesRead: Int)

    private var reloadTimer: Timer?
    private var monthlyTimer: Timer?
    /// Fires every 60s: advances `now` and polls the Codex usage API (the
    /// same run-loop turn as the clock tick, one wakeup instead of two
    /// separate timers). Claude has its own, slower timer below.
    private var apiTimer: Timer?
    /// Fires every 300s (5 min): polls the Claude usage API. Separate from
    /// `apiTimer` because Claude polls far less often than Codex to avoid
    /// tripping its rate limit.
    private var claudeApiTimer: Timer?
    private var started = false
    private var isReloadingMonthly = false
    private var isPollingClaudeAPI = false
    private var isPollingCodexAPI = false
    /// When the 429 backoff for each provider's usage-API poll ends (`nil`
    /// if not currently backing off). Read-only outside the store: the menu
    /// uses it to show "あと N 分" for `.error(.http(429))`.
    private(set) var claudeApiSkipUntil: Date?
    private(set) var codexApiSkipUntil: Date?
    /// Consecutive 429s seen for each provider, back to back with no 200 in
    /// between. Drives the exponential backoff base (`300 * 2^(n-1)`,
    /// capped at 3600) and resets to 0 on any 200.
    private var claudeConsecutive429s = 0
    private var codexConsecutive429s = 0

    /// Base poll interval for each provider's usage API: Claude polls
    /// every 5 minutes (it rate-limits aggressively), Codex every minute.
    static let claudePollInterval: TimeInterval = 300
    static let codexPollInterval: TimeInterval = 60

    /// Latest result from the Claude usage API poll (every 300s).
    private var lastAPIClaudeResult: ReadResult = .corrupt
    /// Latest result from the statusline-file reader (every 30s).
    private var lastFileClaudeResult: ReadResult = .corrupt
    /// Latest result from the Codex usage API poll (every 60s).
    private var lastAPICodexResult: ReadResult = .corrupt
    /// Latest result from the Codex session-log reader (every 30s).
    private var lastFileCodexResult: ReadResult = .corrupt
    /// `reload` skipped the file read because the API had data.
    private var claudeFileStale = false
    private var codexFileStale = false

    init(
        readClaude: @escaping @Sendable () -> ReadResult = { ClaudeLimitsReader.read() },
        readCodex: @escaping @Sendable () -> ReadResult = { CodexLimitsReader.read() },
        readClaudeAPI: @escaping @Sendable () async -> APIReadResult = UsageStore.defaultReadClaudeAPI,
        readCodexAPI: @escaping @Sendable () async -> APIReadResult = UsageStore.defaultReadCodexAPI,
        scanMonthly: @escaping @Sendable () -> (usage: MonthlyUsage?, bytesRead: Int) = UsageStore.defaultScanMonthly,
        scanCodexMonthly: @escaping @Sendable () -> (usage: CodexMonthlyUsage?, bytesRead: Int) = UsageStore.defaultScanCodexMonthly
    ) {
        self.readClaude = readClaude
        self.readCodex = readCodex
        self.readClaudeAPI = readClaudeAPI
        self.readCodexAPI = readCodexAPI
        self.scanClaudeMonthly = scanMonthly
        self.scanCodexMonthly = scanCodexMonthly
    }

    /// Parsed API credentials, kept in memory only for the app's lifetime
    /// so the Keychain / auth.json aren't read on every 60s poll.
    nonisolated private static let claudeCredentialCache = CredentialCache<ClaudeCredentials>()
    nonisolated private static let codexCredentialCache = CredentialCache<CodexCredentials>()

    @Sendable nonisolated static func defaultReadClaudeAPI() async -> APIReadResult {
        await ClaudeUsageAPIReader.read(now: Date(), cache: claudeCredentialCache) { request in
            let (data, response) = try await APISession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            return (data, http)
        }
    }

    @Sendable nonisolated static func defaultReadCodexAPI() async -> APIReadResult {
        await CodexUsageAPIReader.read(now: Date(), cache: codexCredentialCache) { request in
            let (data, response) = try await APISession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            return (data, http)
        }
    }

    /// Updates which providers are disconnected. A provider that just
    /// became disabled has its gauge slots removed immediately (the
    /// Token/month tile is removed at the UI layer, which also reads
    /// `AppSettings.disabledProviders`). Re-enabling a provider doesn't
    /// poll by itself — the caller follows up with a poll (respecting any
    /// active backoff), matching "再接続 → 次の poll で取得".
    func setDisabledProviders(_ providers: Set<Provider>) {
        disabledProviders = providers

        var updatedSlots = slots
        if providers.contains(.claude) {
            updatedSlots[.claude5h] = nil
            updatedSlots[.claudeWeek] = nil
        }
        if providers.contains(.codex) {
            updatedSlots[.codexPrimary] = nil
            updatedSlots[.codexSecondary] = nil
        }
        update(\.slots, to: updatedSlots)
    }

    /// Holds Claude polls until first-run onboarding explains the Keychain prompt.
    private var claudeDeferred = false

    func start(deferClaude: Bool = false) {
        guard !started else { return }
        started = true
        claudeDeferred = deferClaude

        Task { await reload() }
        Task { await reloadMonthly() }
        if !claudeDeferred {
            Task { await pollClaudeAPI() }
        }
        Task { await pollCodexAPI() }

        reloadTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { await self.reload() }
        }

        monthlyTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { await self.reloadMonthly() }
        }

        apiTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.tick(now: Date()) }
            Task { await self.pollCodexAPI() }
        }

        if !claudeDeferred {
            startClaudeApiTimer()
        }

        // Timers don't need sub-second precision: let the system coalesce
        // their wakeups with other work.
        for timer in [reloadTimer, monthlyTimer, apiTimer] {
            timer?.tolerance = 5
        }
    }

    private func startClaudeApiTimer() {
        claudeApiTimer = Timer.scheduledTimer(withTimeInterval: UsageStore.claudePollInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { await self.pollClaudeAPI() }
        }
        claudeApiTimer?.tolerance = 5
    }

    func resumeClaudeIfDeferred() {
        guard claudeDeferred else { return }
        Task { await retryClaudeNow() }
    }

    /// Advances the clock the views count down against. Publishes only on
    /// an actual change.
    func tick(now: Date) {
        update(\.now, to: now)
    }

    /// Assigns a `@Published` property only when the value actually
    /// changed, so a no-op refresh doesn't emit `objectWillChange` (and
    /// with it a SwiftUI re-render plus a panel relayout).
    private func update<T: Equatable>(_ keyPath: ReferenceWritableKeyPath<UsageStore, T>, to value: T) {
        if self[keyPath: keyPath] != value {
            self[keyPath: keyPath] = value
        }
    }

    /// Re-reads the fallback sources (statusline file / Codex session
    /// log), but only for a provider whose usage API isn't currently
    /// delivering gauges: while the API has data the file result is never
    /// shown, so reading it every 30s would be wasted work. A skipped read
    /// is made up the moment that provider's API stops delivering (see
    /// `refreshStaleFileResult`).
    func reload() async {
        let needClaude = !disabledProviders.contains(.claude) && !UsageStore.hasGauges(lastAPIClaudeResult)
        let needCodex = !disabledProviders.contains(.codex) && !UsageStore.hasGauges(lastAPICodexResult)
        claudeFileStale = !needClaude
        codexFileStale = !needCodex
        guard needClaude || needCodex else { return }

        let readClaude = self.readClaude
        let readCodex = self.readCodex
        let (claude, codex): (ReadResult?, ReadResult?) = await Task.detached {
            (needClaude ? readClaude() : nil, needCodex ? readCodex() : nil)
        }.value

        if let claude { lastFileClaudeResult = claude }
        if let codex { lastFileCodexResult = codex }
        let effectiveClaude = disabledProviders.contains(.claude)
            ? .gauges([]) : UsageStore.effective(api: lastAPIClaudeResult, file: lastFileClaudeResult)
        let effectiveCodex = disabledProviders.contains(.codex)
            ? .gauges([]) : UsageStore.effective(api: lastAPICodexResult, file: lastFileCodexResult)

        update(\.slots, to: UsageStore.merge(previous: slots, claude: effectiveClaude, codex: effectiveCodex))
    }

    private nonisolated static func hasGauges(_ result: ReadResult) -> Bool {
        if case .gauges = result { return true }
        return false
    }

    /// After an API poll without gauges, re-reads that provider's fallback
    /// file if `reload` skipped it while the API was healthy.
    private func refreshStaleFileResult(claude: Bool) async {
        if claude {
            guard claudeFileStale, !disabledProviders.contains(.claude) else { return }
            claudeFileStale = false
            let readClaude = self.readClaude
            lastFileClaudeResult = await Task.detached { readClaude() }.value
        } else {
            guard codexFileStale, !disabledProviders.contains(.codex) else { return }
            codexFileStale = false
            let readCodex = self.readCodex
            lastFileCodexResult = await Task.detached { readCodex() }.value
        }
    }

    /// How long to back off after a 429, given the header's `Retry-After`
    /// (if any) and how many consecutive 429s this provider has just seen
    /// (including this one): `max(Retry-After, base * 2^(n-1))`, capped at
    /// `cap`. Both Claude and Codex share this formula and `base`.
    nonisolated static func backoffWait(
        retryAfterHeader: TimeInterval?,
        consecutive429s: Int,
        base: TimeInterval = 300,
        cap: TimeInterval = 3600
    ) -> TimeInterval {
        let exponential = base * pow(2.0, Double(max(consecutive429s - 1, 0)))
        let cappedBase = min(exponential, cap)
        return max(retryAfterHeader ?? 0, cappedBase)
    }

    /// Polls the Claude usage API. Never runs two polls concurrently, and
    /// after a 429 skips polling until the exponential-backoff deadline
    /// (`backoffWait`). A 200 resets the consecutive-429 counter.
    func pollClaudeAPI(now: Date = Date()) async {
        guard !claudeDeferred, !disabledProviders.contains(.claude) else { return }
        guard !isPollingClaudeAPI else { return }
        if let skipUntil = claudeApiSkipUntil, now < skipUntil { return }

        isPollingClaudeAPI = true
        defer { isPollingClaudeAPI = false }

        let readClaudeAPI = self.readClaudeAPI
        let (result, retryAfterHeader, failure) = await readClaudeAPI()

        if failure == .http(429) {
            claudeConsecutive429s += 1
            let wait = UsageStore.backoffWait(retryAfterHeader: retryAfterHeader, consecutive429s: claudeConsecutive429s)
            claudeApiSkipUntil = Date().addingTimeInterval(wait)
        } else {
            claudeConsecutive429s = 0
            // Non-429 failures that still carry an explicit wait (e.g. a
            // Keychain denial) keep their own fixed backoff.
            claudeApiSkipUntil = retryAfterHeader.map { Date().addingTimeInterval($0) }
        }
        lastAPIClaudeResult = result
        lastClaudeAPIPollAt = Date()
        guard !disabledProviders.contains(.claude) else { return }
        update(\.claudeConnection, to: ConnectionState.from(result: result, failure: failure))
        if !UsageStore.hasGauges(result) { await refreshStaleFileResult(claude: true) }

        guard !disabledProviders.contains(.claude) else { return }
        let effectiveClaude = UsageStore.effective(api: lastAPIClaudeResult, file: lastFileClaudeResult)
        update(\.slots, to: UsageStore.mergeClaude(previous: slots, claude: effectiveClaude))
    }

    /// Polls the Codex usage API. Mirrors `pollClaudeAPI`: never runs two
    /// polls of itself concurrently, and after a 429 skips polling until
    /// the exponential-backoff deadline. Runs independently of (and
    /// concurrently with) the Claude poll, since they're separate network
    /// calls.
    func pollCodexAPI() async {
        guard !disabledProviders.contains(.codex) else { return }
        guard !isPollingCodexAPI else { return }
        if let skipUntil = codexApiSkipUntil, Date() < skipUntil { return }

        isPollingCodexAPI = true
        defer { isPollingCodexAPI = false }

        let readCodexAPI = self.readCodexAPI
        let (result, retryAfterHeader, failure) = await readCodexAPI()

        if failure == .http(429) {
            codexConsecutive429s += 1
            let wait = UsageStore.backoffWait(retryAfterHeader: retryAfterHeader, consecutive429s: codexConsecutive429s)
            codexApiSkipUntil = Date().addingTimeInterval(wait)
        } else {
            codexConsecutive429s = 0
            codexApiSkipUntil = retryAfterHeader.map { Date().addingTimeInterval($0) }
        }
        lastAPICodexResult = result
        lastCodexAPIPollAt = Date()
        guard !disabledProviders.contains(.codex) else { return }
        update(\.codexConnection, to: ConnectionState.from(result: result, failure: failure))
        if !UsageStore.hasGauges(result) { await refreshStaleFileResult(claude: false) }

        guard !disabledProviders.contains(.codex) else { return }
        let effectiveCodex = UsageStore.effective(api: lastAPICodexResult, file: lastFileCodexResult)
        update(\.slots, to: UsageStore.mergeCodex(previous: slots, codex: effectiveCodex))
    }

    /// Allows a manual Keychain retry after 60 seconds and preserves HTTP backoff.
    func retryClaudeNow(now: Date = Date()) async {
        if claudeDeferred {
            claudeDeferred = false
            startClaudeApiTimer()
        }
        guard !disabledProviders.contains(.claude) else { return }
        if let last = lastClaudeAPIPollAt, now.timeIntervalSince(last) < 60 {
            return
        }
        if claudeConnection == .keychainDenied, claudeConsecutive429s == 0 {
            claudeApiSkipUntil = nil
        }
        await pollClaudeAPI(now: now)
    }

    /// Called when the right-click menu opens: refreshes a provider's
    /// connection status if its last API poll is stale for *that
    /// provider's own interval* (Claude: ≥300s old, Codex: ≥60s old; or
    /// never polled), so the menu doesn't show stale state right after a
    /// login. `pollClaudeAPI`/`pollCodexAPI` still guard against overlap
    /// and respect any active 429 backoff — this never bypasses it.
    func pollAPIsIfStale(now: Date = Date()) {
        if lastClaudeAPIPollAt == nil || now.timeIntervalSince(lastClaudeAPIPollAt!) >= UsageStore.claudePollInterval {
            Task { await pollClaudeAPI() }
        }
        if lastCodexAPIPollAt == nil || now.timeIntervalSince(lastCodexAPIPollAt!) >= UsageStore.codexPollInterval {
            Task { await pollCodexAPI() }
        }
    }

    /// Scans this month's Claude Code and Codex token usage. Serialized
    /// (never runs two scans concurrently) since the underlying scanners'
    /// file caches are only safe under serial calls.
    func reloadMonthly() async {
        guard !isReloadingMonthly else { return }
        isReloadingMonthly = true
        defer { isReloadingMonthly = false }

        let needClaude = !disabledProviders.contains(.claude)
        let needCodex = !disabledProviders.contains(.codex)
        guard needClaude || needCodex else { return }

        let scanClaudeMonthly = self.scanClaudeMonthly
        let scanCodexMonthly = self.scanCodexMonthly
        let (claudeResult, codexResult): (MonthlyUsage??, CodexMonthlyUsage??) = await Task.detached {
            let claude = needClaude ? scanClaudeMonthly() : nil
            let codex = needCodex ? scanCodexMonthly() : nil
            // The scan reads log files in multi-MB chunks; hand the freed
            // pages back to the system instead of keeping them dirty for
            // the app's lifetime. Skip this when neither scan actually
            // read any bytes (e.g. both files were already caught up).
            if (claude?.bytesRead ?? 0) > 0 || (codex?.bytesRead ?? 0) > 0 {
                malloc_zone_pressure_relief(nil, 0)
            }
            return (claude.map(\.usage), codex.map(\.usage))
        }.value

        if let claudeResult {
            update(\.claudeMonthly, to: claudeResult)
            update(\.claudeMonthlyMissing, to: claudeResult == nil)
        }
        if let codexResult {
            update(\.codexMonthly, to: codexResult)
            update(\.codexMonthlyMissing, to: codexResult == nil)
        }
    }

    @Sendable nonisolated static func defaultScanMonthly() -> (usage: MonthlyUsage?, bytesRead: Int) {
        let usage = sharedScanner.scan(now: Date())
        return (usage, sharedScanner.lastScanBytesRead)
    }

    @Sendable nonisolated static func defaultScanCodexMonthly() -> (usage: CodexMonthlyUsage?, bytesRead: Int) {
        let usage = sharedCodexScanner.scan(now: Date())
        return (usage, sharedCodexScanner.lastScanBytesRead)
    }

    nonisolated(unsafe) private static let sharedScanner = ClaudeMonthlyScanner()
    nonisolated(unsafe) private static let sharedCodexScanner = CodexMonthlyScanner()

    /// Combines a usage-API result with a log/file-reader result: the API
    /// wins whenever it has data, otherwise the file wins whenever IT has
    /// data, otherwise the API result (so `.missing` from the API shows
    /// its message, and `.corrupt` keeps the previous slot). Used for both
    /// Claude (API vs. statusline file) and Codex (API vs. session log).
    nonisolated static func effective(api: ReadResult, file: ReadResult) -> ReadResult {
        if case .gauges = api { return api }
        if case .gauges = file { return file }
        return api
    }

    nonisolated static func mergeClaude(previous: [GaugeID: GaugeSlot], claude: ReadResult) -> [GaugeID: GaugeSlot] {
        var result = previous

        switch claude {
        case .gauges(let gauges):
            let byId = Dictionary(uniqueKeysWithValues: gauges.map { ($0.id, $0) })
            for id in [GaugeID.claude5h, .claudeWeek] {
                if let gauge = byId[id] {
                    result[id] = GaugeSlot(id: id, gauge: gauge, message: nil)
                } else {
                    result[id] = nil
                }
            }
        case .missing(let message):
            result[.claude5h] = GaugeSlot(id: .claude5h, gauge: nil, message: message)
            result[.claudeWeek] = GaugeSlot(id: .claudeWeek, gauge: nil, message: message)
        case .corrupt:
            for id in [GaugeID.claude5h, .claudeWeek] where result[id] == nil {
                result[id] = GaugeSlot(id: id, gauge: nil, message: "データを取得中です")
            }
        }

        return result
    }

    nonisolated static func mergeCodex(previous: [GaugeID: GaugeSlot], codex: ReadResult) -> [GaugeID: GaugeSlot] {
        var result = previous

        switch codex {
        case .gauges(let gauges):
            let byId = Dictionary(uniqueKeysWithValues: gauges.map { ($0.id, $0) })
            for id in [GaugeID.codexPrimary, .codexSecondary] {
                if let gauge = byId[id] {
                    result[id] = GaugeSlot(id: id, gauge: gauge, message: nil)
                } else {
                    result[id] = nil
                }
            }
        case .missing(let message):
            result[.codexPrimary] = GaugeSlot(id: .codexPrimary, gauge: nil, message: message)
            result[.codexSecondary] = nil
        case .corrupt:
            if result[.codexPrimary] == nil {
                result[.codexPrimary] = GaugeSlot(id: .codexPrimary, gauge: nil, message: "Codex を1回起動してください")
            }
        }

        return result
    }

    nonisolated static func merge(
        previous: [GaugeID: GaugeSlot],
        claude: ReadResult,
        codex: ReadResult
    ) -> [GaugeID: GaugeSlot] {
        let afterClaude = mergeClaude(previous: previous, claude: claude)
        return mergeCodex(previous: afterClaude, codex: codex)
    }

    static func visible(_ slots: [GaugeID: GaugeSlot], enabled: Set<GaugeID>) -> [GaugeSlot] {
        GaugeID.allCases
            .filter { enabled.contains($0) }
            .compactMap { slots[$0] }
    }
}
