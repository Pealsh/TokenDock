import Foundation
import ServiceManagement

enum DockEdge: String, CaseIterable {
    case right
    case left
    case top
    case bottom
}

extension DockEdge {
    var title: String {
        switch self {
        case .right: return "右"
        case .left: return "左"
        case .top: return "上"
        case .bottom: return "下"
        }
    }
}

/// Light/dark appearance of the bar and its detail popover.
enum DockAppearance: String, CaseIterable {
    case system
    case dark
    case light
}

extension DockAppearance {
    var title: String {
        switch self {
        case .system: return "システムに合わせる"
        case .dark: return "常にダーク"
        case .light: return "常にライト"
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    private enum Keys {
        static let language = "language"
        static let edge = "edge"
        static let autoHide = "autoHide"
        static let enabledGauges = "enabledGauges"
        static let launchAtLogin = "launchAtLogin"
        static let appearance = "appearance"
        static let scale = "scale"
        static let offset = "offset"
        static let showClaudeMonth = "showClaudeMonth"
        static let showCodexMonth = "showCodexMonth"
        static let disabledProviders = "disabledProviders"
        /// 初回の案内 (Task 4): once set, the onboarding window never
        /// shows again on launch.
        static let didOnboard = "didOnboard"
        /// Pre-Codex key name; migrated into `showClaudeMonth` on first launch.
        static let legacyShowMonthTokens = "showMonthTokens"
        /// Pre-2026-12-07 discrete size key (小/中/大); migrated into
        /// `scale` on first read (see `legacyScale`).
        static let legacySize = "size"
    }

    static let minScale: CGFloat = 0.6
    static let maxScale: CGFloat = 1.6

    static func clampScale(_ value: CGFloat) -> CGFloat {
        min(max(value, minScale), maxScale)
    }

    /// Maps the old discrete size (小/中/大) to its equivalent continuous
    /// scale, for migrating `size` → `scale` on first read after the
    /// 2026-12-07 change. Unknown raw values migrate to nothing (the normal
    /// 1.0 default applies).
    static func legacyScale(for rawSize: String) -> CGFloat? {
        switch rawSize {
        case "small": return 0.8
        case "medium": return 1.0
        case "large": return 1.25
        default: return nil
        }
    }

    private let defaults: UserDefaults
    private let loginItem: (Bool) throws -> Void
    private let loginItemStatus: () -> Bool
    private var isRevertingLaunchAtLogin = false

    @Published var language: AppLanguage {
        didSet { defaults.set(language.rawValue, forKey: Keys.language) }
    }

    @Published var edge: DockEdge {
        didSet { defaults.set(edge.rawValue, forKey: Keys.edge) }
    }

    @Published var autoHide: Bool {
        didSet { defaults.set(autoHide, forKey: Keys.autoHide) }
    }

    @Published var enabledGauges: Set<GaugeID> {
        didSet {
            defaults.set(enabledGauges.map(\.rawValue), forKey: Keys.enabledGauges)
        }
    }

    @Published var appearance: DockAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }

    /// Continuous bar scale (2026-12-07 addition, replacing the discrete
    /// 小/中/大 size): clamped to `0.6...1.6`. A manually-published
    /// computed property (not `@Published`) so an out-of-range value
    /// clamps in a single assignment (no re-entrant `didSet`), and a
    /// UserDefaults write (and `objectWillChange`) only happens when the
    /// clamped value actually differs from the current one — assigning
    /// the same value repeatedly writes once, not every time.
    var scale: CGFloat {
        get { _scale }
        set {
            let clamped = AppSettings.clampScale(newValue)
            guard clamped != _scale else { return }
            objectWillChange.send()
            _scale = clamped
            defaults.set(Double(_scale), forKey: Keys.scale)
        }
    }
    private var _scale: CGFloat

    /// Where the bar sits along its edge: 0...1 fraction of the bar's
    /// center, 0 at the visual start (top for a vertical edge, left for a
    /// horizontal one), 1 at the visual end. Default 0.5 is centered.
    /// Manually-published for the same reason as `scale` above.
    var offset: CGFloat {
        get { _offset }
        set {
            let clamped = min(max(newValue, 0), 1)
            guard clamped != _offset else { return }
            objectWillChange.send()
            _offset = clamped
            defaults.set(Double(_offset), forKey: Keys.offset)
        }
    }
    private var _offset: CGFloat

    @Published var showClaudeMonth: Bool {
        didSet { defaults.set(showClaudeMonth, forKey: Keys.showClaudeMonth) }
    }

    @Published var showCodexMonth: Bool {
        didSet { defaults.set(showCodexMonth, forKey: Keys.showCodexMonth) }
    }

    /// Services the user turned off (2026-12-07 切断 addition): TokenDock
    /// stops polling/reading/scanning for them and hides their gauge and
    /// Token slots, without touching the Claude Code / Codex CLI login
    /// itself. Persisted as `[String]` raw values.
    @Published var disabledProviders: Set<Provider> {
        didSet {
            defaults.set(disabledProviders.map(\.rawValue), forKey: Keys.disabledProviders)
        }
    }

    /// 初回の案内 (spec §3): `false` only for a genuinely brand-new user —
    /// see `hasExistingSettings` for how an upgrading user skips it.
    @Published var didOnboard: Bool {
        didSet { defaults.set(didOnboard, forKey: Keys.didOnboard) }
    }

    @Published var launchAtLogin: Bool {
        didSet {
            // Revert path: always persist the settled value, regardless of
            // whether it happens to equal oldValue, so defaults never keep a
            // failed attempt that was never actually applied.
            if isRevertingLaunchAtLogin {
                defaults.set(launchAtLogin, forKey: Keys.launchAtLogin)
                return
            }
            guard launchAtLogin != oldValue else { return }
            do {
                try loginItem(launchAtLogin)
                defaults.set(launchAtLogin, forKey: Keys.launchAtLogin)
            } catch {
                isRevertingLaunchAtLogin = true
                launchAtLogin = loginItemStatus()
                isRevertingLaunchAtLogin = false
            }
        }
    }

    init(
        defaults: UserDefaults = .standard,
        loginItem: @escaping (Bool) throws -> Void = AppSettings.systemLoginItem,
        loginItemStatus: @escaping () -> Bool = AppSettings.systemLoginItemStatus
    ) {
        self.language = defaults.string(forKey: Keys.language).flatMap(AppLanguage.init(rawValue:)) ?? .english
        self.defaults = defaults
        self.loginItem = loginItem
        self.loginItemStatus = loginItemStatus

        if let rawEdge = defaults.string(forKey: Keys.edge),
           let storedEdge = DockEdge(rawValue: rawEdge) {
            self.edge = storedEdge
        } else {
            self.edge = .right
        }

        self.autoHide = defaults.object(forKey: Keys.autoHide) as? Bool ?? false

        if let rawGauges = defaults.array(forKey: Keys.enabledGauges) as? [String] {
            self.enabledGauges = Set(rawGauges.compactMap(GaugeID.init(rawValue:)))
        } else {
            self.enabledGauges = Set(GaugeID.allCases)
        }

        self.appearance = defaults.string(forKey: Keys.appearance).flatMap(DockAppearance.init(rawValue:)) ?? .system

        // Assigned to the backing `_scale`/`_offset` directly (not through
        // the `scale`/`offset` setters) so loading stored values never
        // triggers a redundant UserDefaults write or `objectWillChange`.
        if let storedScale = defaults.object(forKey: Keys.scale) as? Double {
            self._scale = AppSettings.clampScale(CGFloat(storedScale))
        } else if let legacyRaw = defaults.string(forKey: Keys.legacySize), let migrated = AppSettings.legacyScale(for: legacyRaw) {
            self._scale = migrated
        } else {
            self._scale = 1.0
        }

        if let storedOffset = defaults.object(forKey: Keys.offset) as? Double {
            self._offset = min(max(CGFloat(storedOffset), 0), 1)
        } else {
            self._offset = 0.5
        }

        if let value = defaults.object(forKey: Keys.showClaudeMonth) as? Bool {
            self.showClaudeMonth = value
        } else if let legacy = defaults.object(forKey: Keys.legacyShowMonthTokens) as? Bool {
            // Migrate the pre-Codex setting: it meant "show the month tile",
            // which is now specifically Claude's.
            self.showClaudeMonth = legacy
        } else {
            self.showClaudeMonth = true
        }
        self.showCodexMonth = defaults.object(forKey: Keys.showCodexMonth) as? Bool ?? true

        if let rawDisabled = defaults.array(forKey: Keys.disabledProviders) as? [String] {
            self.disabledProviders = Set(rawDisabled.compactMap(Provider.init(rawValue:)))
        } else {
            self.disabledProviders = []
        }

        // Existing-user detection (Task 4) reads whatever was in `defaults`
        // *before* this init writes anything of its own below, and runs
        // only once per install: the very first init with no `didOnboard`
        // key decides, then writes `didOnboard` right away — `true` for
        // an existing user, but also explicitly `false` for a genuinely
        // brand-new one. That explicit `false` matters: without it, a
        // brand-new user who sees the onboarding window but closes it
        // without 始める has no `didOnboard` key yet, so the *next* init
        // would re-run this same detection — and by then `launchAtLogin`
        // (one of the detection keys, see below) has been written by this
        // very init, so it would wrongly look like an existing install.
        if let storedDidOnboard = defaults.object(forKey: Keys.didOnboard) as? Bool {
            self.didOnboard = storedDidOnboard
        } else {
            let isExistingUser = AppSettings.hasExistingSettings(in: defaults)
            self.didOnboard = isExistingUser
            defaults.set(isExistingUser, forKey: Keys.didOnboard)
        }

        // The login item can be toggled in System Settings, so the real
        // status wins over the remembered value (didSet doesn't run in
        // init, so nothing is registered/unregistered here). Only written
        // back to `defaults` when it actually changed (or was never
        // stored before): on every other init this is a no-op read, so it
        // can't be mistaken by `hasExistingSettings` (above) for "this
        // install has used TokenDock before".
        let launchAtLogin = loginItemStatus()
        self.launchAtLogin = launchAtLogin
        if (defaults.object(forKey: Keys.launchAtLogin) as? Bool) != launchAtLogin {
            defaults.set(launchAtLogin, forKey: Keys.launchAtLogin)
        }
    }

    /// Existing-user detection (spec §3): someone upgrading from before
    /// 初回の案内 existed already has settings but no `didOnboard` key —
    /// they should never see the onboarding window. True whenever any of
    /// the settings a real session would have written is present. Pure:
    /// only reads `defaults`, never writes.
    nonisolated static func hasExistingSettings(in defaults: UserDefaults) -> Bool {
        let keys = [
            Keys.edge, Keys.scale, Keys.offset, Keys.appearance,
            Keys.enabledGauges, Keys.disabledProviders, Keys.launchAtLogin
        ]
        return keys.contains { defaults.object(forKey: $0) != nil }
    }

    nonisolated static func systemLoginItem(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    nonisolated static func systemLoginItemStatus() -> Bool {
        SMAppService.mainApp.status == .enabled
    }
}
