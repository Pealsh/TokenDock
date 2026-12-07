import Foundation

/// Refuses every redirect: a 3xx response could otherwise be used to leak
/// the `Authorization` header to an unexpected host.
final class APISessionDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

/// Shared session for the usage-API polls (Claude + Codex), both of which
/// send a bearer token in a request header. Ephemeral and with every form
/// of on-disk/cross-process caching disabled, so that token is never
/// persisted to `Cache.db`, cookie storage, or shared credential storage.
enum APISession {
    static let delegate = APISessionDelegate()

    static let shared: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }()
}
