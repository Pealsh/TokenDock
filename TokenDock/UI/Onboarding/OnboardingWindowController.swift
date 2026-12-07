import AppKit
import SwiftUI

/// Owns the 初回の案内 window (spec §3): a normal titled `NSWindow`
/// hosting `OnboardingView` via `NSHostingController` — not the bar's
/// `NonActivatingPanel` style, since this is a real window the user
/// closes or finishes like any other. One instance for the app's
/// lifetime (`shared`): `show` replaces its content each time so
/// "案内をもう一度見る" always starts a fresh page 1, and re-showing after
/// a close doesn't leak windows.
@MainActor
final class OnboardingWindowController: NSWindowController {
    static let shared = OnboardingWindowController()

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "TokenDock"
        window.isReleasedWhenClosed = false
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Shows the window at `startPage` (always `.intro` in production;
    /// a DEBUG screenshot run can start elsewhere via `-OnboardingPage`).
    /// Activates the app first — an `LSUIElement` app has no Dock icon to
    /// click, so without this the window can open behind whatever else is
    /// in front (same reasoning as `DockPanelController.openSettings`).
    /// Closing the window (red button, or `Esc`-adjacent window close)
    /// never sets `didOnboard`; only `OnboardingView`'s 「始める」 does,
    /// right before it calls back here to close.
    func show(settings: AppSettings, store: UsageStore, accounts: AccountsModel, startPage: OnboardingPage = .intro) {
        guard let window else { return }

        let hostingController = NSHostingController(
            rootView: OnboardingView(
                startPage: startPage,
                onFinish: { [weak self] in self?.close() },
                onSizeChange: { [weak self] size in self?.resize(to: size) }
            )
            .environmentObject(settings)
            .environmentObject(store)
            .environmentObject(accounts)
        )
        window.contentViewController = hostingController

        NSApp.activate()
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    /// Resizes the window to `OnboardingView`'s measured content size
    /// (its `onSizeChange`), so each page's own height applies instead of
    /// a fixed one (page 3 is much shorter than page 2's two account
    /// rows). Deliberately *not* `NSHostingController.sizingOptions =
    /// [.preferredContentSize]`: that automatic tracking crashes here
    /// (AppKit throws "too many Update Constraints in Window passes") for
    /// this non-resizable titled window, so sizing is done by hand
    /// instead, driven by the view's own measurement.
    private func resize(to contentSize: CGSize) {
        guard let window else { return }
        let currentContentSize = window.contentView?.frame.size ?? contentSize
        guard currentContentSize != contentSize else { return }

        var frame = window.frame
        let heightDelta = contentSize.height - currentContentSize.height
        frame.size.height += heightDelta
        frame.origin.y -= heightDelta // keep the top edge fixed as height changes
        frame.size.width = contentSize.width
        window.setFrame(frame, display: true)
    }
}
