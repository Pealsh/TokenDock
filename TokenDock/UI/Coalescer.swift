import Foundation

/// Collapses a burst of `setNeedsRun()` calls into a single `action` run on
/// the next turn of the main run loop. `DockPanelController` uses it so a
/// store refresh that touches several `@Published` properties (each one an
/// `objectWillChange`) relays out the panel once, not once per property.
@MainActor
final class Coalescer {
    private let schedule: (@escaping @MainActor () -> Void) -> Void
    private let action: @MainActor () -> Void
    private var isScheduled = false

    init(
        schedule: @escaping (@escaping @MainActor () -> Void) -> Void = { block in
            DispatchQueue.main.async { MainActor.assumeIsolated { block() } }
        },
        action: @escaping @MainActor () -> Void
    ) {
        self.schedule = schedule
        self.action = action
    }

    func setNeedsRun() {
        guard !isScheduled else { return }
        isScheduled = true
        schedule { [weak self] in
            guard let self else { return }
            self.isScheduled = false
            self.action()
        }
    }
}
