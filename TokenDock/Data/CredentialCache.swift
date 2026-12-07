import Foundation

/// Holds one parsed credential IN MEMORY ONLY (never written anywhere,
/// never logged), plus a stamp describing the source it came from (e.g.
/// auth.json's modification date). Lets the usage-API readers skip the
/// Keychain (which may show a permission prompt) and auth.json on almost
/// every poll. Lock-protected: polls run off the main actor.
final class CredentialCache<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value?
    private var stamp: Date?

    init() {}

    /// The cached value, if there is one and `isUsable(value, stamp)`.
    func value(where isUsable: (Value, Date?) -> Bool) -> Value? {
        lock.lock(); defer { lock.unlock() }
        guard let value, isUsable(value, stamp) else { return nil }
        return value
    }

    func store(_ value: Value, stamp: Date? = nil) {
        lock.lock(); defer { lock.unlock() }
        self.value = value
        self.stamp = stamp
    }

    /// True when the cache holds no value, but has already recorded
    /// `stamp` as a source known to produce none (e.g. Codex's auth.json
    /// in API-key mode). Lets a caller skip re-reading that source until
    /// the stamp (its modification date) actually changes.
    func isKnownEmpty(at stamp: Date?) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return value == nil && self.stamp != nil && self.stamp == stamp
    }

    /// Records that `stamp` is already known to produce no usable value,
    /// without storing one.
    func recordEmpty(at stamp: Date?) {
        lock.lock(); defer { lock.unlock() }
        value = nil
        self.stamp = stamp
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        value = nil
        stamp = nil
    }
}
