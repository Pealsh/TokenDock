import Foundation

/// The gauge toggle's label, shared by the Display tab (and formerly the
/// right-click menu's own "ゲージ" submenu, before the 2026-12-07 settings
/// window reorganization moved it out): the window's actual name
/// (`Claude 5h` / `Claude Week` / `Codex 30d` …, same as the ring's
/// `detailTitle`) once the window length is known, else the generic
/// `id.title` (`Codex 主枠` / `Codex 副枠`) before any data for that gauge
/// has arrived.
enum GaugeNaming {
    static func menuTitle(for id: GaugeID, slots: [GaugeID: GaugeSlot]) -> String {
        // Claude's windows are a fixed length regardless of data (see
        // `GaugeID.fixedWindowSeconds`), so they already show the short
        // form even with no slot at all; Codex has no fixed length, so it
        // falls back to the generic id title until a gauge arrives.
        guard let windowSeconds = slots[id]?.gauge?.windowSeconds ?? id.fixedWindowSeconds else {
            return id.title
        }
        return "\(id.provider.displayName) \(WindowName.label(seconds: windowSeconds))"
    }
}
