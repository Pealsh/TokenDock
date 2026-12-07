import AppKit

/// Auto-hide for the bar panel: watches mouse-moved events (global + local
/// monitors) while auto-hide is on, slides/fades the bar in when the
/// pointer reaches the screen edge's hot zone, and out again 1s after it
/// leaves the bar. Split out of `DockPanelController`; it only touches the
/// bar panel's frame/alpha/ordering.
@MainActor
final class AutoHideController {
    private let panel: NSPanel
    private let settings: AppSettings
    /// Called when the bar starts hiding (the hover detail goes with it).
    private let onHide: () -> Void

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var hideTimer: Timer?
    private var hotZone: CGRect = .zero

    private(set) var isRevealed: Bool
    /// The bar's current length along its edge, kept up to date by the
    /// owner's relayout so reveal/hide animate to the right frames.
    var length: CGFloat = DockLayout.emptyLength
    /// The bar's continuous scale (2026-12-07 addition), kept up
    /// to date by the owner's relayout so reveal/hide animate to frames of
    /// the right thickness.
    var scale: CGFloat = 1.0
    /// Where the bar sits along its edge (`AppSettings.offset`,
    /// 2026-12-07 drag-to-move addition), kept up to date by the owner's
    /// relayout so reveal/hide animate to the right position.
    var offset: CGFloat = 0.5
    /// True while the bar is being dragged: auto-hide is fully suspended
    /// (no reveal/hide from mouse movement) so a drag never gets fought by
    /// the hide timer.
    private var isSuspended = false

    /// True when the bar should be off screen right now.
    var isHidden: Bool { settings.autoHide && !isRevealed }

    /// Suspends auto-hide for the duration of a drag (2026-12-07 addition):
    /// cancels any pending hide and ignores mouse movement until `resume()`.
    func suspend() {
        isSuspended = true
        cancelHideTimer()
    }

    /// Resumes normal auto-hide behavior after a drag ends.
    func resume() {
        isSuspended = false
    }

    init(panel: NSPanel, settings: AppSettings, onHide: @escaping () -> Void) {
        self.panel = panel
        self.settings = settings
        self.onHide = onHide
        isRevealed = !settings.autoHide
    }

    /// Brings monitors and the hot zone in line with the current settings
    /// and screen. Called from the owner's relayout.
    func sync(screen: NSScreen) {
        if settings.autoHide {
            installMonitorsIfNeeded()
        } else {
            removeMonitors()
            cancelHideTimer()
            isRevealed = true
        }
        hotZone = DockLayout.hotZone(edge: settings.edge, screenFrame: screen.frame)
    }

    private func installMonitorsIfNeeded() {
        guard globalMouseMonitor == nil else { return }
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            self?.handleMouseMoved()
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            self?.handleMouseMoved()
            return event
        }
    }

    private func removeMonitors() {
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        globalMouseMonitor = nil
        localMouseMonitor = nil
    }

    private func handleMouseMoved() {
        guard settings.autoHide, !isSuspended else { return }
        let location = NSEvent.mouseLocation

        if hotZone.contains(location) {
            cancelHideTimer()
            if !isRevealed { reveal() }
            return
        }

        if isRevealed {
            if panel.frame.contains(location) {
                cancelHideTimer()
            } else {
                scheduleHide()
            }
        }
    }

    /// Puts the bar at its hidden frame, orders it in, then slides and
    /// fades it into place.
    private func reveal() {
        guard let screen = NSScreen.screens.first else { return }
        isRevealed = true
        let hiddenFrame = DockLayout.frame(edge: settings.edge, visibleFrame: screen.visibleFrame, length: length, hidden: true, scale: scale, offset: offset)
        let frame = DockLayout.frame(edge: settings.edge, visibleFrame: screen.visibleFrame, length: length, hidden: false, scale: scale, offset: offset)
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.setFrame(hiddenFrame, display: false)
            panel.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            self.panel.animator().setFrame(frame, display: true)
            self.panel.animator().alphaValue = 1
        }
    }

    /// Slides and fades the bar out, then orders it out so nothing is left
    /// visible or clickable (see `DockPanelController.relayout`).
    private func hide() {
        guard let screen = NSScreen.screens.first else { return }
        isRevealed = false
        onHide()
        let frame = DockLayout.frame(edge: settings.edge, visibleFrame: screen.visibleFrame, length: length, hidden: true, scale: scale, offset: offset)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            self.panel.animator().setFrame(frame, display: true)
            self.panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, !self.isRevealed else { return }
                self.panel.orderOut(nil)
            }
        }
    }

    private func scheduleHide() {
        guard hideTimer == nil else { return }
        hideTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.hideTimer = nil
                self?.hide()
            }
        }
    }

    private func cancelHideTimer() {
        hideTimer?.invalidate()
        hideTimer = nil
    }
}
