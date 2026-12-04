import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(OSLog)
    import OSLog
#endif

internal class AdMoaiClient {
    private let baseURL: String
    private let apiVersion: String?
    private let defaultLanguage: String?
    private let session: URLSession
    private let logger: Logger

    init(
        baseURL: String,
        apiVersion: String? = nil,
        defaultLanguage: String? = nil,
        sessionConfiguration: URLSessionConfiguration = .default,
        logger: Logger
    ) {
        self.baseURL = baseURL
        self.apiVersion = apiVersion
        self.defaultLanguage = defaultLanguage
        self.logger = logger
        self.session = URLSession(configuration: sessionConfiguration)
    }

    private func send<T: Decodable>(_ request: HTTPRequest) async throws -> APIResponse<T> {
        guard let url = URL(string: "\(self.baseURL)\(request.path)") else {
            self.logger.error("Invalid URL: \(self.baseURL)\(request.path)")
            throw APIError.invalidURL
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.method.rawValue
        // Deliberately does NOT pin a timeout here. A hardcoded 30s used to override whatever the
        // publisher configured on their URLSessionConfiguration, so `timeoutIntervalForRequest`
        // was silently ignored for every decision request. The session's value now applies.

        request.headers?.forEach { key, value in
            urlRequest.setValue(value, forHTTPHeaderField: key)
        }

        if let body = request.body {
            urlRequest.httpBody = body
        }

        do {
            // The network time of this answer (BR-1): from handing the built request to the
            // transport until the complete body is in memory, before anything reads it. Kept only
            // when the body decodes below; an error, a timeout or a cancellation measures nothing.
            let startNs = MonotonicClock.nowNs()
            let (data, response) = try await session.data(for: urlRequest)
            let endNs = MonotonicClock.nowNs()

            guard let httpResponse = response as? HTTPURLResponse else {
                self.logger.error("Invalid response type: \(type(of: response))")
                throw APIError.invalidResponse
            }

            // Deprecation-aware logging — runs for both build configurations (before the
            // DEBUG/release status switch). Scoped to decision responses: tracking is
            // fire-and-forget and does not inspect response headers (documented limitation).
            warnIfDeprecated(httpResponse)

            // One status contract for both build configurations.
            //
            // DEBUG used to treat 200...499 as success and attempt to decode, so a 400 or 422
            // surfaced as a decoded response while a release build raised a typed error for the
            // same response. A publisher integrating against a misconfigured placement saw the
            // request "work" in Xcode and fail in production — the worst possible split, because
            // the environment where you debug is the one that hides the error.
            //
            // The raw body is still logged in DEBUG below, so debug builds keep the diagnostic
            // detail without changing what the SDK returns.
            #if DEBUG
                if httpResponse.statusCode >= 400, let raw = String(data: data, encoding: .utf8) {
                    self.logger.debug(
                        "HTTP \(httpResponse.statusCode) body: \(raw, privacy: .public)"
                    )
                }
            #endif
            // Every 4xx other than 422 used to drop its body, so a 400 the engine explained
            // (`10009`: a field this workspace does not accept, zero ads) reached the app as a
            // bare "Bad Request" in release builds. The engine's codes now travel with the error.
            let refusals = (400 ... 499).contains(httpResponse.statusCode) && httpResponse.statusCode != 422
                ? Self.engineErrors(in: data) : []
            switch httpResponse.statusCode {
            case 400 ... 499 where !refusals.isEmpty:
                // Logged once, by the `catch let error as APIError` below.
                throw APIError.requestRejected(status: httpResponse.statusCode, errors: refusals)
            case 200:
                do {
                    let rawBody = String(data: data, encoding: .utf8)
                    // A deadline in the body (a form's `expiresAt`) is placed on the monotonic clock
                    // from when this response arrived, by the server's own `Date`.
                    let decoder = JSONDecoder()
                    decoder.userInfo[ServerTimeAnchor.userInfoKey] = ServerTimeAnchor.capture(
                        dateHeader: httpResponse.value(forHTTPHeaderField: "Date")
                    )
                    let timing = DecisionTiming.measured(startNs: startNs, endNs: endNs)
                    decoder.userInfo[DecisionTiming.userInfoKey] = timing
                    var decoded = try APIResponse(
                        response: httpResponse,
                        body: decoder.decode(APIResponseBody<T>.self, from: data),
                        rawBody: rawBody
                    )
                    decoded.decisionTiming = timing
                    return decoded
                } catch {
                    self.logger.error("Decoding error: \(error.localizedDescription)")
                    throw APIError.decodingError(error)
                }
            case 422:
                do {
                    let response = try JSONDecoder().decode(
                        APIResponseBody<[AdMoaiError]>.self, from: data
                    )
                    throw APIError.validationError(response.errors ?? [])
                } catch let error as APIError {
                    self.logger.error("\(error.description)")
                    throw error
                } catch {
                    self.logger.error("Validation error decoding failed: \(error)")
                    throw APIError.validationError([])
                }
            case 400:
                self.logger.error("Bad request error")
                throw APIError.clientError(.badRequest)
            case 404:
                self.logger.error("Not found error")
                throw APIError.clientError(.notFound)
            case 405:
                self.logger.error("Method not allowed error")
                throw APIError.clientError(.methodNotAllowed)
            case 410:
                self.logger.error("Gone error")
                throw APIError.clientError(.gone)
            case 429:
                self.logger.error("Too many requests error")
                throw APIError.clientError(.tooManyRequests)
            case 500 ... 599:
                self.logger.error("Server error: \(httpResponse.statusCode)")
                throw APIError.serverError(httpResponse.statusCode)
            default:
                self.logger.error("Unexpected status code: \(httpResponse.statusCode)")
                throw APIError.unexpectedStatusCode(httpResponse.statusCode)
            }
        } catch let error as APIError {
            self.logger.error("\(error.description)")
            throw error
        } catch {
            self.logger.error("Network error: \(error.localizedDescription)")
            throw APIError.networkError(error)
        }
    }

    /// The engine's `errors` list from an error response, or empty when the body is empty, not
    /// JSON, or carries no errors.
    internal static func engineErrors(in data: Data) -> [AdMoaiError] {
        (try? JSONDecoder().decode(APIResponseBody<[AdMoaiError]>.self, from: data))?.errors ?? []
    }

    /// Logs a one-line warning when the engine flags the negotiated API version as deprecated
    /// via `X-API-Deprecated: true`, surfacing the optional `Sunset` / `X-API-Sunset` date.
    private func warnIfDeprecated(_ response: HTTPURLResponse) {
        guard
            let message = AdMoaiClient.deprecationMessage(
                isDeprecated: response.value(forHTTPHeaderField: "X-API-Deprecated"),
                sunset: response.value(forHTTPHeaderField: "Sunset")
                    ?? response.value(forHTTPHeaderField: "X-API-Sunset")
            )
        else { return }
        self.logger.warning("\(message, privacy: .public)")
    }

    /// Pure, testable deprecation-message builder. Returns `nil` unless `isDeprecated` is
    /// exactly `"true"` (case-insensitive); otherwise a user-facing warning, including the
    /// sunset date when present.
    internal static func deprecationMessage(isDeprecated: String?, sunset: String?) -> String? {
        guard (isDeprecated ?? "").lowercased() == "true" else { return nil }
        if let sunset, !sunset.isEmpty {
            return "Admoai API version is deprecated (sunset: \(sunset)). Consider updating SDKConfig.apiVersion."
        }
        return "Admoai API version is deprecated. Consider updating SDKConfig.apiVersion."
    }

    func createDecisionRequest(_ request: DecisionRequest) throws -> HTTPRequest {
        let body = try JSONEncoder().encode(request)

        var headers: [String: String] = [
            "Content-Type": "application/json",
            "Accept": "application/json",
            // Set per-request rather than relying on the session's httpAdditionalHeaders. A
            // publisher supplying their own URLSessionConfiguration silently dropped the SDK
            // User-Agent, which is what identifies SDK traffic in engine logs and analytics.
            "User-Agent": "AdMoaiSDK/\(SDK_VERSION)",
        ]

        // Add Accept-Language header if configured
        if let defaultLanguage {
            headers["Accept-Language"] = defaultLanguage
        }

        // Add API version header if configured
        if let apiVersion {
            headers["X-Decision-Version"] = apiVersion
        }

        return HTTPRequest(
            path: "/v1/decision",
            method: .post,
            headers: headers,
            body: body
        )
    }

    func getDecisionRequest(_ request: DecisionRequest) throws -> HTTPRequest {
        try createDecisionRequest(request)
    }

    internal func requestDecision(_ request: DecisionRequest) async throws -> APIResponse<
        DecisionResponse
    > {
        let httpRequest = try createDecisionRequest(request)
        return try await send(httpRequest)
    }
}

public struct APIResponse<T: Decodable> {
    public let response: HTTPURLResponse
    public let body: APIResponseBody<T>
    public let rawBody: String?
    /// The measured network time and id of this answer, set only when it decoded. Never public.
    var decisionTiming: DecisionTiming?

    init(response: HTTPURLResponse, body: APIResponseBody<T>, rawBody: String?) {
        self.response = response
        self.body = body
        self.rawBody = rawBody
    }
}

public struct APIResponseBody<T: Decodable>: Decodable {
    public let success: Bool
    public let data: T?
    public let errors: [AdMoaiError]?
    public let warnings: [AdMoaiWarning]?
}

extension APIResponseBody {
    private enum TolerantKeys: String, CodingKey { case success, data, errors, warnings }

    /// Tolerant Reader envelope (PR B): never throws on a well-formed HTTP body. `success`
    /// reads as `== true` (default false), `data` degrades to `nil` if it fails to decode,
    /// and `errors`/`warnings` drop malformed entries.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: TolerantKeys.self)
        self.success = (try? c.decode(Bool.self, forKey: .success)) ?? false
        // The decision list is the one array the generic `data` decode can't make
        // element-tolerant on its own — a single non-object entry would fail the whole
        // `[Decision]` decode. Special-case it so malformed/non-object decisions are dropped
        // and the good ones preserved, matching the Tolerant Reader policy for every other array.
        if T.self == DecisionResponse.self {
            if let decisions =
                (try? c.decode([SafelyDecodable<Decision>].self, forKey: .data))?.compactMap(\.value)
            {
                self.data = decisions as? T
            } else {
                self.data = nil
            }
        } else {
            self.data = try? c.decode(T.self, forKey: .data)
        }
        self.errors =
            (try? c.decode([SafelyDecodable<AdMoaiError>].self, forKey: .errors))?
                .compactMap(\.value)
        self.warnings =
            (try? c.decode([SafelyDecodable<AdMoaiWarning>].self, forKey: .warnings))?
                .compactMap(\.value)
    }
}

public struct AdMoaiError: Decodable, Equatable {
    public let code: Int
    public let message: String
}

public struct AdMoaiWarning: Decodable, Equatable {
    public let code: Int
    public let message: String
}

public enum APIError: Error, CustomStringConvertible, Equatable {
    case invalidURL
    case networkError(Error)
    case decodingError(Error)
    case invalidResponse
    case serverError(Int)
    /// HTTP 422: the engine refused the request's content. The codes are in the errors.
    case validationError([AdMoaiError])
    /// HTTP 4xx without the engine's error body (for example from a proxy or a CDN), so there is
    /// no code to read.
    case clientError(HTTPStatus)
    /// HTTP 4xx other than 422 from the engine, which always sends its error body: 400 (for
    /// example `10009`, a field the workspace does not accept), 404, 405, 410, 429. Back-off code
    /// matches the status here, e.g. `case .requestRejected(429, _)`, or reads ``httpStatus``.
    case requestRejected(status: Int, errors: [AdMoaiError])
    case unexpectedStatusCode(Int)
    case encodingError(String)

    public var description: String {
        switch self {
        case .invalidURL:
            return "Invalid URL"
        case let .networkError(error):
            return "Network error: \(error.localizedDescription)"
        case let .decodingError(error):
            return "Decoding error: \(error.localizedDescription)"
        case .invalidResponse:
            return "Invalid response from server"
        case let .serverError(code):
            return "Server error with status code: \(code)"
        case let .validationError(errors):
            if !errors.isEmpty {
                let messages = errors.map { "[\($0.code)] \($0.message)" }
                return "Validation errors:\n" + messages.joined(separator: "\n")
            }
            return "Validation error: Unknown"
        case let .clientError(status):
            return "Client error: \(status.rawValue) - \(status.description)"
        case let .requestRejected(status, errors):
            let messages = errors.map { "[\($0.code)] \($0.message)" }
            return "Request rejected (HTTP \(status)):\n" + messages.joined(separator: "\n")
        case let .unexpectedStatusCode(code):
            return "Unexpected status code: \(code)"
        case let .encodingError(message):
            return "Encoding error: \(message)"
        }
    }

    /// Four of the nine cases were missing, so `.clientError(.badRequest)` compared unequal to
    /// itself — the `default: return false` swallowed them. `APIError` is public and declares
    /// `Equatable`, so a publisher writing `error == .clientError(.notFound)` silently never
    /// matched. The remaining `default` now only covers genuinely different cases.
    public static func == (lhs: APIError, rhs: APIError) -> Bool {
        switch (lhs, rhs) {
        case (.invalidURL, .invalidURL):
            true
        case (.invalidResponse, .invalidResponse):
            true
        case let (.networkError(lhsError), .networkError(rhsError)):
            lhsError.localizedDescription == rhsError.localizedDescription
        case let (.decodingError(lhsError), .decodingError(rhsError)):
            lhsError.localizedDescription == rhsError.localizedDescription
        case let (.serverError(lhsCode), .serverError(rhsCode)):
            lhsCode == rhsCode
        case let (.validationError(lhsErrors), .validationError(rhsErrors)):
            lhsErrors == rhsErrors
        case let (.clientError(lhsStatus), .clientError(rhsStatus)):
            lhsStatus == rhsStatus
        case let (.requestRejected(lhsStatus, lhsErrors), .requestRejected(rhsStatus, rhsErrors)):
            lhsStatus == rhsStatus && lhsErrors == rhsErrors
        case let (.unexpectedStatusCode(lhsCode), .unexpectedStatusCode(rhsCode)):
            lhsCode == rhsCode
        case let (.encodingError(lhsMessage), .encodingError(rhsMessage)):
            lhsMessage == rhsMessage
        default:
            false
        }
    }

    /// The engine's codes and messages behind this error: those of a ``validationError(_:)``
    /// (422) or a ``requestRejected(status:errors:)`` (any other 4xx). Empty for every other
    /// error, which carries no engine code.
    public var engineErrors: [AdMoaiError] {
        switch self {
        case let .validationError(errors), let .requestRejected(_, errors):
            errors
        default:
            []
        }
    }

    /// The HTTP status behind this error, so one check works whether or not the response carried
    /// the engine's error body: 422 for ``validationError(_:)``, the status of
    /// ``requestRejected(status:errors:)``, ``clientError(_:)``, ``serverError(_:)`` and
    /// ``unexpectedStatusCode(_:)``. `nil` when no HTTP response was received or decoded.
    public var httpStatus: Int? {
        switch self {
        case .validationError:
            422
        case let .requestRejected(status, _):
            status
        case let .clientError(status):
            status.rawValue
        case let .serverError(code), let .unexpectedStatusCode(code):
            code
        case .invalidURL, .networkError, .decodingError, .invalidResponse, .encodingError:
            nil
        }
    }
}

public struct HTTPRequest {
    public let path: String
    public let method: HTTPMethod
    public let headers: [String: String]?
    public let body: Data?

    public init(
        path: String,
        method: HTTPMethod,
        headers: [String: String]? = nil,
        body: Data? = nil
    ) {
        self.path = path
        self.method = method
        self.headers = headers
        self.body = body
    }
}

public enum HTTPMethod: String {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
}

public enum HTTPStatus: Int {
    case ok = 200
    case badRequest = 400
    case notFound = 404
    case methodNotAllowed = 405
    case gone = 410
    case unprocessableEntity = 422
    case tooManyRequests = 429
    case internalServerError = 500

    var description: String {
        switch self {
        case .ok: "OK"
        case .badRequest: "Bad Request"
        case .notFound: "Not Found"
        case .methodNotAllowed: "Method Not Allowed"
        case .gone: "Gone"
        case .unprocessableEntity: "Unprocessable Entity"
        case .tooManyRequests: "Too Many Requests"
        case .internalServerError: "Internal Server Error"
        }
    }
}
