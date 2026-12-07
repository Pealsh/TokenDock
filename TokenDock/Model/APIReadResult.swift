import Foundation

/// Why a usage-API read produced `.corrupt`, so callers (the connection
/// state in the right-click menu) never have to infer it from side
/// channels such as the backoff length.
enum APIFailure: Equatable, Sendable {
    /// The Keychain refused access (not simply "no item found").
    case keychainDenied
    /// The credentials file exists but couldn't be read (e.g. permissions).
    case unreadable
    /// Non-200 response (including 429).
    case http(Int)
    /// Transport error, or the response came from an unexpected host.
    case network
    /// Malformed credentials or response body.
    case decode
    /// The saved access token has already expired.
    case expired
}

/// One usage-API read: the gauges (or why there are none), how long to wait
/// before the next poll (`nil` = normal cadence), and, for `.corrupt`, the
/// explicit reason.
typealias APIReadResult = (result: ReadResult, retryAfter: TimeInterval?, failure: APIFailure?)
