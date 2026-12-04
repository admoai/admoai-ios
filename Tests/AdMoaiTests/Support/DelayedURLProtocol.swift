@testable import AdMoai
import Foundation

/// HTTP stub that answers like a slow network: the response headers go out at once, the body only
/// after `delayMs`, or the request fails with `failure` after the same wait.
///
/// For tests that need the time `session.data(for:)` takes to be controlled. Holds its settings in
/// `static` state like ``MockURLProtocol``, so every test that uses it lives under the serialized
/// ``MockNetworkTests`` suite.
final class DelayedURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var _delayMs = 0
    private static var _body = Data("{}".utf8)
    private static var _failure: URLError.Code?

    static func configure(delayMs: Int, body: Data, failure: URLError.Code? = nil) {
        lock.lock(); defer { lock.unlock() }
        _delayMs = delayMs
        _body = body
        _failure = failure
    }

    private static var settings: (delayMs: Int, body: Data, failure: URLError.Code?) {
        lock.lock(); defer { lock.unlock() }
        return (_delayMs, _body, _failure)
    }

    /// An `SDKConfig` whose sessions route through this protocol.
    static func config(apiVersion: String? = "2025-11-01") -> SDKConfig {
        let sc = URLSessionConfiguration.ephemeral
        sc.protocolClasses = [DelayedURLProtocol.self]
        return SDKConfig(baseUrl: "https://api.mock.admoai.com", apiVersion: apiVersion, sessionConfiguration: sc)
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let settings = DelayedURLProtocol.settings
        let url = request.url ?? URL(string: "https://mock.invalid")!
        if settings.failure == nil {
            let response = HTTPURLResponse(
                url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(settings.delayMs)) { [weak self] in
            guard let self else { return }
            if let failure = settings.failure {
                client?.urlProtocol(self, didFailWithError: URLError(failure))
                return
            }
            client?.urlProtocol(self, didLoad: settings.body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
