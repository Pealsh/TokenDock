import AppKit
import Combine
import SwiftUI

/// Owns the dock bar panel and wires it to the store/settings: relays out
/// (coalesced) on any change and on screen-parameter changes, builds the
/// right-click menu, and decides what the hover detail shows. Auto-hide
/// lives in `AutoHideController`, the detail popover in
/// `DetailPanelController`.
@MainActor
final class DockPanelController {
    private let store: UsageStore
    private let settings: AppSettings

    private let barPanel: NSPanel
    private let barHostingView: ContextMenuHostingView<DockBarView>
    /// The bar panel's `contentView`: Liquid Glass + content layout.
    private let barGlassView: BarGlassView
    private let detail = DetailPanelController()
    private let autoHide: AutoHideController

    private let menuController: DockMenuController
    private var cancellables: Set<AnyCancellable> = []
    /// Collapses bursts of settings/store changes into one relayout per
    /// run-loop turn. Set at the end of `init` (it captures `self`).
    private var relayoutCoalescer: Coalescer?

    /// What's actually on the bar right now, in the same order
    /// `DockBarView` renders it — the single source of truth both share
    /// (see `VisibleSlots`), so a disabled provider's gauges/Token tile
    /// are excluded from the panel's length and hover-index mapping
    /// exactly when they're excluded from the bar itself.
    private var itemsCache: [VisibleSlotItem] = []

    /// True while the bar is being dragged to a new position along its
    /// edge (2026-12-07 addition): `relayout` leaves the panel's frame
    /// alone while this is set, so it doesn't fight the live drag.
    private var isDraggingBar = false

    /// The SwiftUI `Settings` scene's `OpenSettingsAction`, captured from
    /// `DockBarView`'s environment on its first appear — there's no way
    /// to reach it from AppKit otherwise. `nil` until the bar has
    /// actually appeared at least once (e.g. still `nil` right after
    /// launch if auto-hide starts the bar off screen) — see `openSettings`
    /// for the fallback while it's `nil`.
    private var openSettingsAction: OpenSettingsAction?
    /// Fires once, the first time `openSettingsAction` is captured — only
    /// `DebugLaunchArguments` uses this, to retry opening the Settings
    /// window once the bar (and with it, a real `openSettingsAction`) has
    /// actually appeared.
    var onBarDidAppear: (() -> Void)?

    init(store: UsageStore, settings: AppSettings) {
        self.store = store
        self.settings = settings

        barPanel = NonActivatingPanel.make(ignoresMouseEvents: false)
        barHostingView = ContextMenuHostingView(rootView: DockBarView(store: store, settings: settings, onHover: { _ in }))
        barHostingView.sizingOptions = []
        barGlassView = BarGlassView(content: barHostingView)
        barPanel.contentView = barGlassView

        menuController = DockMenuController(store: store, settings: settings)
        let detail = self.detail
        autoHide = AutoHideController(panel: barPanel, settings: settings, onHide: { detail.dismiss() })

        // All stored properties are set by this point, so it's safe to
        // capture `self` from here on.
        barHostingView.rootView = DockBarView(
            store: store,
            settings: settings,
            onHover: { [weak self] index in self?.handleHover(index) },
            onSettingsActionAvailable: { [weak self] action in
                guard let self else { return }
                openSettingsAction = action
                let callback = onBarDidAppear
                onBarDidAppear = nil
                callback?()
            }
        )
        barHostingView.menuProvider = { [weak menuController] in
            menuController?.makeMenu() ?? NSMenu()
        }
        menuController.openSettingsAction = { [weak self] in self?.openSettings() }
        barHostingView.onDragChanged = { [weak self] location in self?.handleDragChanged(at: location) }
        barHostingView.onDragEnded = { [weak self] location in self?.handleDragEnded(at: location) }

        relayoutCoalescer = Coalescer { [weak self] in self?.relayout() }
    }

    func start() {
        // `objectWillChange` fires before the new value is stored, so the
        // relayout runs on the next run-loop turn (coalesced).
        settings.objectWillChange
            .sink { [weak self] _ in self?.relayoutCoalescer?.setNeedsRun() }
            .store(in: &cancellables)
        store.objectWillChange
            .sink { [weak self] _ in self?.relayoutCoalescer?.setNeedsRun() }
            .store(in: &cancellables)

        // Mirrors `AppSettings.disabledProviders` into the store (2026-12-07
        // 切断 addition) so disabling/re-enabling a provider from anywhere
        // (currently the right-click menu's gauge toggles don't offer
        // this yet — Task 2's accounts UI will) actually stops/resumes its
        // API poll, file/log read and monthly scan. The value loaded from
        // UserDefaults at launch is applied directly (no "just
        // re-enabled" poll — there was nothing running to resume); only
        // later changes go through `applyDisabledProviders`.
        // `@Published` emits the new value before storing it, so
        // `dropFirst` skips the one fired during `AppSettings.init`, and
        // `removeDuplicates` keeps an unrelated settings change from
        // re-triggering this.
        lastDisabledProviders = settings.disabledProviders
        store.setDisabledProviders(settings.disabledProviders)
        settings.$disabledProviders
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] providers in self?.applyDisabledProviders(providers) }
            .store(in: &cancellables)

        menuController.start()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        // Orders the bar in (or keeps it out while auto-hidden).
        relayout()
    }

    @objc private func screenParametersChanged() {
        relayout()
    }

    /// "設定…": an `LSUIElement` app has no Dock icon or menu bar to click
    /// on, so without `activate()` the Settings window can open behind
    /// whatever else is in front (spec's Review Focus #3). Also called
    /// directly (not through the menu) by `DebugLaunchArguments` for
    /// scripted screenshots in DEBUG builds.
    ///
    /// Doesn't depend on the bar having appeared: if `openSettingsAction`
    /// isn't captured yet (e.g. called right at launch while auto-hide
    /// still has the bar off screen), falls back to the standard
    /// selector, which still works once the Settings window already
    /// exists from an earlier call in this run.
    func openSettings() {
        NSApp.activate()
        if let openSettingsAction {
            openSettingsAction()
        } else {
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        }
    }

    /// Tracks the previous `disabledProviders` so a re-enabled provider
    /// (present last time, absent now) can be polled right away.
    private var lastDisabledProviders: Set<Provider> = []

    private func applyDisabledProviders(_ providers: Set<Provider>) {
        let reenabled = lastDisabledProviders.subtracting(providers)
        lastDisabledProviders = providers
        store.setDisabledProviders(providers)
        if reenabled.contains(.claude) {
            Task { await store.pollClaudeAPI() }
        }
        if reenabled.contains(.codex) {
            Task { await store.pollCodexAPI() }
        }
    }

    // MARK: - Layout

    private func relayout() {
        guard let screen = NSScreen.screens.first else { return }

        let scale = settings.scale
        itemsCache = VisibleSlots.items(
            slots: store.slots,
            enabledGauges: settings.enabledGauges,
            showClaudeMonth: settings.showClaudeMonth,
            showCodexMonth: settings.showCodexMonth,
            disabledProviders: settings.disabledProviders
        )
        let length = DockLayout.length(slotCount: totalSlotCount, scale: scale)
        autoHide.length = length
        autoHide.scale = scale
        autoHide.offset = settings.offset
        autoHide.sync(screen: screen)

        applyAppearance()

        let edgeChanged = barGlassView.edge != settings.edge
        barGlassView.edge = settings.edge
        barGlassView.scale = scale

        // A drag is actively positioning the panel itself (see
        // `handleDragChanged`); don't fight it by snapping back to the
        // settings-derived frame mid-drag.
        if !isDraggingBar {
            let hidden = autoHide.isHidden
            let frame = DockLayout.frame(edge: settings.edge, visibleFrame: screen.visibleFrame, length: length, hidden: hidden, scale: scale, offset: settings.offset)
            // The bar's shape depends only on its frame and edge: when
            // neither changed, leave the window (and its glass/shadow)
            // alone. SwiftUI redraws the rings on its own when their data
            // changes.
            if barPanel.frame != frame || edgeChanged {
                barPanel.setFrame(frame, display: true)
                barPanel.invalidateShadow()
            }
            if hidden, barPanel.isVisible || barPanel.alphaValue != 0 {
                // The hidden frame is only "past the edge" of the visible
                // frame: on the top edge that's over the menu bar, on a
                // Dock edge it's over the Dock, next to another display
                // it's on that display. So a hidden bar is taken off
                // screen entirely.
                barPanel.alphaValue = 0
                barPanel.orderOut(nil)
            } else if !hidden {
                if barPanel.alphaValue != 1 { barPanel.alphaValue = 1 }
                if !barPanel.isVisible { barPanel.orderFrontRegardless() }
            }
        }

        if let hoveredIndex = detail.hoveredIndex {
            if hoveredIndex < totalSlotCount {
                showDetail(for: hoveredIndex)
            } else {
                detail.dismiss()
            }
        }
    }

    /// Gauge slots plus the enabled, non-disabled trailing month-tokens
    /// tiles — `itemsCache.count`.
    private var totalSlotCount: Int {
        itemsCache.count
    }

    private func detailContent(at index: Int) -> DetailContent? {
        guard itemsCache.indices.contains(index) else { return nil }
        switch itemsCache[index] {
        case .gauge(let slot):
            return .gauge(slot)
        case .month(.claude):
            return .month(.claude(store.claudeMonthly))
        case .month(.codex):
            return .month(.codex(store.codexMonthly))
        }
    }

    /// Light/dark for both panels. `nil` follows the system appearance.
    private func applyAppearance() {
        let appearance: NSAppearance?
        switch settings.appearance {
        case .system: appearance = nil
        case .dark: appearance = NSAppearance(named: .darkAqua)
        case .light: appearance = NSAppearance(named: .aqua)
        }
        if barPanel.appearance != appearance { barPanel.appearance = appearance }
        if detail.panel.appearance != appearance { detail.panel.appearance = appearance }
    }

    // MARK: - Hover detail

    private func handleHover(_ index: Int?) {
        guard let index, index < totalSlotCount else {
            detail.dismiss()
            return
        }
        showDetail(for: index)
    }

    private func showDetail(for index: Int) {
        guard let content = detailContent(at: index) else { return }
        detail.show(content, now: store.now, slotIndex: index, edge: settings.edge, barFrame: barPanel.frame, scale: settings.scale, language: settings.language)
    }

    // MARK: - Drag-to-move (2026-12-07 addition)

    /// Fires repeatedly while the bar is being dragged (≥4pt moved from
    /// mouse-down, see `ContextMenuHostingView`): moves the panel along its
    /// edge to follow `location`, closes the hover detail, and suspends
    /// auto-hide for the duration of the drag.
    private func handleDragChanged(at location: NSPoint) {
        guard let screen = NSScreen.screens.first else { return }
        if !isDraggingBar {
            isDraggingBar = true
            detail.dismiss()
            autoHide.suspend()
        }
        let visibleFrame = screen.visibleFrame
        let edge = settings.edge
        let fraction = DockLayout.offsetFraction(edge: edge, location: location, visibleFrame: visibleFrame)
        let length = DockLayout.length(slotCount: totalSlotCount, scale: settings.scale)
        let frame = DockLayout.frame(edge: edge, visibleFrame: visibleFrame, length: length, hidden: false, scale: settings.scale, offset: fraction)
        barPanel.setFrame(frame, display: true)
    }

    /// Ends a drag: snaps to a different edge if `location` landed closer
    /// to one (`DockLayout.snapEdge`), persists the new `offset` (and
    /// `edge`, if it changed) to settings, and resumes auto-hide. The next
    /// `relayout` (triggered by the settings change) takes over the
    /// panel's frame from here on.
    private func handleDragEnded(at location: NSPoint) {
        defer {
            isDraggingBar = false
            autoHide.resume()
        }
        guard isDraggingBar, let screen = NSScreen.screens.first else { return }

        let currentEdge = settings.edge
        let newEdge = DockLayout.snapEdge(current: currentEdge, location: location, screenFrame: screen.frame)
        let fraction = DockLayout.offsetFraction(edge: newEdge, location: location, visibleFrame: screen.visibleFrame)
        settings.offset = fraction
        if newEdge != currentEdge {
            settings.edge = newEdge
        }
    }
}
