import XCTest
import Combine
@testable import TokenDock

@MainActor
final class AppSettingsTests: XCTestCase {

    func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: UUID().uuidString)!
    }

    func test_defaults() {
        let settings = AppSettings(defaults: makeDefaults(), loginItemStatus: { false })

        XCTAssertEqual(settings.edge, .right)
        XCTAssertEqual(settings.autoHide, false)
        XCTAssertEqual(settings.enabledGauges, Set(GaugeID.allCases))
        XCTAssertEqual(settings.launchAtLogin, false)
    }

    func test_language_defaults_to_english_and_remembers_japanese() {
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults, loginItemStatus: { false })
        XCTAssertEqual(settings.language, .english)
        settings.language = .japanese
        XCTAssertEqual(AppSettings(defaults: defaults, loginItemStatus: { false }).language, .japanese)
    }

    func test_persists() {
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults)

        settings.edge = .bottom
        settings.enabledGauges = [.claude5h]

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.edge, .bottom)
        XCTAssertEqual(reloaded.enabledGauges, [.claude5h])
    }

    func test_unknown_edge_falls_back_to_right() {
        let defaults = makeDefaults()
        defaults.set("diagonal", forKey: "edge")

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.edge, .right)
    }

    func test_unknown_gauge_raw_values_are_ignored() {
        let defaults = makeDefaults()
        defaults.set(["claude5h", "bogus"], forKey: "enabledGauges")

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.enabledGauges, [.claude5h])
    }

    func test_showClaudeMonth_default_and_persist() {
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults)

        XCTAssertEqual(settings.showClaudeMonth, true)

        settings.showClaudeMonth = false

        XCTAssertEqual(defaults.bool(forKey: "showClaudeMonth"), false)
        XCTAssertEqual(AppSettings(defaults: defaults).showClaudeMonth, false)
    }

    func test_showCodexMonth_default_and_persist() {
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults)

        XCTAssertEqual(settings.showCodexMonth, true)

        settings.showCodexMonth = false

        XCTAssertEqual(defaults.bool(forKey: "showCodexMonth"), false)
        XCTAssertEqual(AppSettings(defaults: defaults).showCodexMonth, false)
    }

    /// The pre-Codex key `showMonthTokens` meant "show the month tile",
    /// which is now Claude's specifically: it should migrate into
    /// `showClaudeMonth` on first read, without affecting `showCodexMonth`.
    func test_showMonthTokens_migrates_into_showClaudeMonth() {
        let defaults = makeDefaults()
        defaults.set(false, forKey: "showMonthTokens")

        let settings = AppSettings(defaults: defaults)

        XCTAssertEqual(settings.showClaudeMonth, false)
        XCTAssertEqual(settings.showCodexMonth, true)
    }

    /// Once `showClaudeMonth` has its own stored value, the legacy key is
    /// no longer consulted.
    func test_showClaudeMonth_stored_value_wins_over_legacy_key() {
        let defaults = makeDefaults()
        defaults.set(false, forKey: "showMonthTokens")
        defaults.set(true, forKey: "showClaudeMonth")

        let settings = AppSettings(defaults: defaults)

        XCTAssertEqual(settings.showClaudeMonth, true)
    }

    func test_appearance_defaults_to_system() {
        let settings = AppSettings(defaults: makeDefaults())
        XCTAssertEqual(settings.appearance, .system)
    }

    func test_appearance_persists() {
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults)

        settings.appearance = .dark

        XCTAssertEqual(defaults.string(forKey: "appearance"), "dark")
        XCTAssertEqual(AppSettings(defaults: defaults).appearance, .dark)
    }

    func test_unknown_appearance_falls_back_to_system() {
        let defaults = makeDefaults()
        defaults.set("sepia", forKey: "appearance")

        XCTAssertEqual(AppSettings(defaults: defaults).appearance, .system)
    }

    func test_appearance_titles() {
        XCTAssertEqual(DockAppearance.allCases, [.system, .dark, .light])
        XCTAssertEqual(DockAppearance.system.title, "システムに合わせる")
        XCTAssertEqual(DockAppearance.dark.title, "常にダーク")
        XCTAssertEqual(DockAppearance.light.title, "常にライト")
    }

    func test_scale_defaults_to_1() {
        let settings = AppSettings(defaults: makeDefaults())
        XCTAssertEqual(settings.scale, 1.0)
    }

    func test_scale_persists() {
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults)

        settings.scale = 1.3

        XCTAssertEqual(defaults.double(forKey: "scale"), 1.3)
        XCTAssertEqual(AppSettings(defaults: defaults).scale, 1.3)
    }

    func test_scale_assignment_clamps_to_range() {
        let settings = AppSettings(defaults: makeDefaults())

        settings.scale = 99
        XCTAssertEqual(settings.scale, 1.6)

        settings.scale = -5
        XCTAssertEqual(settings.scale, 0.6)
    }

    func test_scale_stored_out_of_range_clamps_on_load() {
        let defaults = makeDefaults()
        defaults.set(5.0, forKey: "scale")

        XCTAssertEqual(AppSettings(defaults: defaults).scale, 1.6)

        defaults.set(0.1, forKey: "scale")
        XCTAssertEqual(AppSettings(defaults: defaults).scale, 0.6)
    }

    /// The old discrete `size` key (小/中/大) migrates to its equivalent
    /// continuous `scale` the first time settings are read after the
    /// 2026-12-07 change.
    func test_legacy_size_migrates_to_scale() {
        let defaults = makeDefaults()
        defaults.set("small", forKey: "size")
        XCTAssertEqual(AppSettings(defaults: defaults).scale, 0.8)

        let mediumDefaults = makeDefaults()
        mediumDefaults.set("medium", forKey: "size")
        XCTAssertEqual(AppSettings(defaults: mediumDefaults).scale, 1.0)

        let largeDefaults = makeDefaults()
        largeDefaults.set("large", forKey: "size")
        XCTAssertEqual(AppSettings(defaults: largeDefaults).scale, 1.25)
    }

    func test_stored_scale_wins_over_legacy_size() {
        let defaults = makeDefaults()
        defaults.set("small", forKey: "size")
        defaults.set(1.4, forKey: "scale")

        XCTAssertEqual(AppSettings(defaults: defaults).scale, 1.4)
    }

    func test_unknown_legacy_size_falls_back_to_default_scale() {
        let defaults = makeDefaults()
        defaults.set("huge", forKey: "size")

        XCTAssertEqual(AppSettings(defaults: defaults).scale, 1.0)
    }

    func test_offset_defaults_to_half() {
        let settings = AppSettings(defaults: makeDefaults())
        XCTAssertEqual(settings.offset, 0.5)
    }

    func test_offset_persists() {
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults)

        settings.offset = 0.2

        XCTAssertEqual(defaults.double(forKey: "offset"), 0.2)
        XCTAssertEqual(AppSettings(defaults: defaults).offset, 0.2)
    }

    func test_offset_clamps_to_0_1() {
        let settings = AppSettings(defaults: makeDefaults())

        settings.offset = 2
        XCTAssertEqual(settings.offset, 1)

        settings.offset = -1
        XCTAssertEqual(settings.offset, 0)
    }

    func test_edge_titles() {
        XCTAssertEqual(DockEdge.right.title, "右")
        XCTAssertEqual(DockEdge.left.title, "左")
        XCTAssertEqual(DockEdge.top.title, "上")
        XCTAssertEqual(DockEdge.bottom.title, "下")
    }

    private struct LoginItemFailure: Error {}

    func test_launchAtLogin_revert_persists_fallback_status_to_defaults() {
        let defaults = makeDefaults()
        let settings = AppSettings(
            defaults: defaults,
            loginItem: { _ in throw LoginItemFailure() },
            loginItemStatus: { false }
        )

        settings.launchAtLogin = true

        XCTAssertEqual(settings.launchAtLogin, false)
        XCTAssertEqual(defaults.bool(forKey: "launchAtLogin"), false)
    }

    func test_launchAtLogin_persists_final_value_on_success() {
        let defaults = makeDefaults()
        var calls: [Bool] = []
        var registered = false
        let settings = AppSettings(
            defaults: defaults,
            loginItem: { enabled in calls.append(enabled); registered = enabled },
            loginItemStatus: { registered }
        )

        settings.launchAtLogin = true

        XCTAssertEqual(calls, [true])
        XCTAssertEqual(defaults.bool(forKey: "launchAtLogin"), true)
    }

    /// The login item can be toggled in System Settings behind the app's
    /// back, so the real status wins over what UserDefaults remembers.
    func test_launchAtLogin_initialized_from_real_status_enabled() {
        let defaults = makeDefaults()
        defaults.set(false, forKey: "launchAtLogin")

        let settings = AppSettings(defaults: defaults, loginItem: { _ in XCTFail("must not register on init") }, loginItemStatus: { true })

        XCTAssertEqual(settings.launchAtLogin, true)
        XCTAssertEqual(defaults.bool(forKey: "launchAtLogin"), true)
    }

    func test_launchAtLogin_initialized_from_real_status_disabled() {
        let defaults = makeDefaults()
        defaults.set(true, forKey: "launchAtLogin")

        let settings = AppSettings(defaults: defaults, loginItem: { _ in XCTFail("must not unregister on init") }, loginItemStatus: { false })

        XCTAssertEqual(settings.launchAtLogin, false)
        XCTAssertEqual(defaults.bool(forKey: "launchAtLogin"), false)
    }

    // MARK: - disabledProviders

    func test_disabledProviders_defaults_to_empty() {
        let settings = AppSettings(defaults: makeDefaults())
        XCTAssertEqual(settings.disabledProviders, [])
    }

    func test_disabledProviders_persists_as_rawValues() {
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults)

        settings.disabledProviders = [.claude]

        XCTAssertEqual(defaults.array(forKey: "disabledProviders") as? [String], ["claude"])
        XCTAssertEqual(AppSettings(defaults: defaults).disabledProviders, [.claude])
    }

    func test_disabledProviders_unknown_raw_values_are_ignored() {
        let defaults = makeDefaults()
        defaults.set(["claude", "bogus"], forKey: "disabledProviders")

        XCTAssertEqual(AppSettings(defaults: defaults).disabledProviders, [.claude])
    }

    // MARK: - reducing UserDefaults writes (2026-12-07)

    /// Counts how many times each key has been written via `set(_:forKey:)`.
    /// Only the `Any?` overload is overridden: UserDefaults' `Double`
    /// overload (used by `AppSettings.scale`/`.offset`) funnels into it
    /// internally, so overriding both would double-count a single write.
    final class CountingUserDefaults: UserDefaults {
        private(set) var writeCounts: [String: Int] = [:]

        override func set(_ value: Any?, forKey defaultName: String) {
            writeCounts[defaultName, default: 0] += 1
            super.set(value, forKey: defaultName)
        }
    }

    func test_scale_same_value_assigned_repeatedly_writes_once() {
        let defaults = CountingUserDefaults(suiteName: UUID().uuidString)!
        let settings = AppSettings(defaults: defaults)

        for _ in 0..<10 {
            settings.scale = 1.3
        }

        XCTAssertEqual(defaults.writeCounts["scale"], 1)
    }

    func test_scale_out_of_range_emits_objectWillChange_once() {
        let settings = AppSettings(defaults: makeDefaults())
        var emissions = 0
        let cancellable = settings.objectWillChange.sink { _ in emissions += 1 }

        settings.scale = 99 // clamps to 1.6 in a single assignment, no re-entrant didSet

        cancellable.cancel()
        XCTAssertEqual(settings.scale, 1.6)
        XCTAssertEqual(emissions, 1)
    }

    func test_offset_same_value_assigned_repeatedly_writes_once() {
        let defaults = CountingUserDefaults(suiteName: UUID().uuidString)!
        let settings = AppSettings(defaults: defaults)

        for _ in 0..<10 {
            settings.offset = 0.2
        }

        XCTAssertEqual(defaults.writeCounts["offset"], 1)
    }

    func test_offset_out_of_range_emits_objectWillChange_once() {
        let settings = AppSettings(defaults: makeDefaults())
        var emissions = 0
        let cancellable = settings.objectWillChange.sink { _ in emissions += 1 }

        settings.offset = 2 // clamps to 1 in a single assignment, no re-entrant didSet

        cancellable.cancel()
        XCTAssertEqual(settings.offset, 1)
        XCTAssertEqual(emissions, 1)
    }

    // MARK: - didOnboard (Task 4: 初回の案内)

    func test_didOnboard_defaults_to_false_for_a_brand_new_user() {
        let settings = AppSettings(defaults: makeDefaults(), loginItemStatus: { false })
        XCTAssertFalse(settings.didOnboard)
    }

    func test_didOnboard_persists() {
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults, loginItemStatus: { false })

        settings.didOnboard = true

        let reloaded = AppSettings(defaults: defaults, loginItemStatus: { false })
        XCTAssertTrue(reloaded.didOnboard)
    }

    func test_existing_user_with_prior_settings_is_treated_as_already_onboarded() {
        // Someone upgrading from before 初回の案内 existed has settings
        // (e.g. a custom `edge`) but no `didOnboard` key at all. They
        // should never see the onboarding window.
        let defaults = makeDefaults()
        defaults.set(DockEdge.left.rawValue, forKey: "edge")

        let settings = AppSettings(defaults: defaults, loginItemStatus: { false })

        XCTAssertTrue(settings.didOnboard)
        // Silently persisted, so later reads (e.g. the Settings window)
        // see the same thing without redoing the detection.
        XCTAssertEqual(defaults.object(forKey: "didOnboard") as? Bool, true)
    }

    /// Regression: a brand-new user who sees the onboarding window but
    /// closes it without pressing 始める (so `didOnboard` is never
    /// explicitly set true) must still see it again next launch. This
    /// used to break because `launchAtLogin` — unconditionally rewritten
    /// into `defaults` on *every* init — is also one of the
    /// existing-user detection keys: the second init would see its own
    /// first init's `launchAtLogin` write and wrongly conclude "existing
    /// user", flipping `didOnboard` to true.
    func test_second_init_without_finishing_onboarding_still_shows_it_for_a_brand_new_user() {
        let defaults = makeDefaults()
        _ = AppSettings(defaults: defaults, loginItemStatus: { false }) // launch 1: onboarding shown, not finished

        let secondLaunch = AppSettings(defaults: defaults, loginItemStatus: { false })

        XCTAssertFalse(secondLaunch.didOnboard)
    }

    /// The flip side: a genuine existing user (settings from before
    /// `didOnboard` existed) must stay "already onboarded" across
    /// repeated launches, not just the first one after upgrading.
    func test_existing_user_detection_persists_across_multiple_inits() {
        let defaults = makeDefaults()
        defaults.set(DockEdge.left.rawValue, forKey: "edge")

        let firstLaunch = AppSettings(defaults: defaults, loginItemStatus: { false })
        XCTAssertTrue(firstLaunch.didOnboard)

        let secondLaunch = AppSettings(defaults: defaults, loginItemStatus: { false })
        XCTAssertTrue(secondLaunch.didOnboard)
    }

    func test_hasExistingSettings_is_false_for_empty_defaults() {
        XCTAssertFalse(AppSettings.hasExistingSettings(in: makeDefaults()))
    }

    func test_hasExistingSettings_detects_each_relevant_key() {
        let keysAndValues: [(String, Any)] = [
            ("edge", DockEdge.left.rawValue),
            ("scale", 1.2),
            ("offset", 0.3),
            ("appearance", DockAppearance.dark.rawValue),
            ("enabledGauges", ["claude5h"]),
            ("disabledProviders", ["codex"]),
            ("launchAtLogin", true)
        ]

        for (key, value) in keysAndValues {
            let defaults = makeDefaults()
            defaults.set(value, forKey: key)
            XCTAssertTrue(AppSettings.hasExistingSettings(in: defaults), "expected \(key) to count as an existing setting")
        }
    }

    func test_hasExistingSettings_ignores_unrelated_keys() {
        let defaults = makeDefaults()
        defaults.set(true, forKey: "someUnrelatedKey")
        XCTAssertFalse(AppSettings.hasExistingSettings(in: defaults))
    }
}
