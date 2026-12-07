import XCTest
@testable import TokenDock

final class APISessionTests: XCTestCase {
    func test_shared_session_disables_all_caching() {
        let config = APISession.shared.configuration
        XCTAssertNil(config.urlCache)
        XCTAssertEqual(config.requestCachePolicy, .reloadIgnoringLocalAndRemoteCacheData)
        XCTAssertNil(config.httpCookieStorage)
        XCTAssertFalse(config.httpShouldSetCookies)
        XCTAssertNil(config.urlCredentialStorage)
    }

    func test_delegate_refuses_redirects() {
        let delegate = APISessionDelegate()
        let request = URLRequest(url: URL(string: "https://example.com/redirected")!)
        let response = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 302, httpVersion: nil, headerFields: nil)!

        let task = APISession.shared.dataTask(with: request)
        let expectation = expectation(description: "completion called with nil")
        delegate.urlSession(APISession.shared, task: task, willPerformHTTPRedirection: response, newRequest: request) { newRequest in
            XCTAssertNil(newRequest)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 1)
    }
}
