#if canImport(Network)
    import AdMoai
    import Foundation
    import Network
    import Testing

    /// What an app that sets no `defaultLanguage` really sends on Apple platforms (adhub#10042).
    ///
    /// The SDK adds `Accept-Language` only when `defaultLanguage` is set. When it is not, Apple's URL
    /// loading adds the system's own languages (for example `en-US,en;q=0.9`) on the way out, so an
    /// iOS app never sends a request with no language: the engine serves it in the device's language,
    /// where Android and Flutter send none and get the default language. That is why "no language" is
    /// not a shared scenario. This pins it, against a loopback server in this process: if the platform
    /// or the SDK starts sending none, this fails and adhub#10042 must be revisited.
    @Suite(.serialized)
    struct SystemAcceptLanguageTests {
        @Test func aRequestWithNoDefaultLanguageCarriesTheSystemsAcceptLanguage() async throws {
            let server = try HeaderEchoServer()
            defer { server.stop() }
            let base = try await "http://127.0.0.1:\(server.start())"

            // What the system sends on its own: a plain URLSession request, no SDK.
            _ = try? await URLSession(configuration: .ephemeral).data(from: #require(URL(string: base + "/plain")))
            let system = try #require(server.headers(forPathPrefix: "/plain")?["accept-language"])
            #expect(!system.trimmingCharacters(in: .whitespaces).isEmpty, "the system sends a language of its own")

            // The SDK with no defaultLanguage: the system's header goes out, not none.
            let unset = AdMoai(config: SDKConfig(baseUrl: base, sessionConfiguration: .ephemeral))
            _ = try? await unset.requestAds(unset.createRequestBuilder().addPlacement(key: "home").build())
            let sent = try #require(
                server.headers(forPathPrefix: "/v1/decision"),
                "the SDK's decision request reached the loopback server"
            )
            #expect(sent["accept-language"] == system, "no defaultLanguage sends the system's Accept-Language")
        }

        @Test func aDefaultLanguageReplacesTheSystemsAcceptLanguage() async throws {
            let server = try HeaderEchoServer()
            defer { server.stop() }
            let base = try await "http://127.0.0.1:\(server.start())"

            let set = AdMoai(config: SDKConfig(baseUrl: base, defaultLanguage: "fr", sessionConfiguration: .ephemeral))
            _ = try? await set.requestAds(set.createRequestBuilder().addPlacement(key: "home").build())
            let sent = try #require(server.headers(forPathPrefix: "/v1/decision"))
            #expect(sent["accept-language"] == "fr", "the SDK's own language is sent, alone")
        }
    }

    /// A one-request-per-connection HTTP server on a free loopback port that records each request's
    /// path and headers (names lowercased) and answers `200 {}`.
    private final class HeaderEchoServer: @unchecked Sendable {
        private let listener: NWListener
        private let queue = DispatchQueue(label: "HeaderEchoServer")
        private let lock = NSLock()
        private var seen: [(path: String, headers: [String: String])] = []

        init() throws {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            listener = try NWListener(using: parameters)
        }

        /// Starts listening and returns the port.
        func start() async throws -> UInt16 {
            listener.newConnectionHandler = { [weak self] connection in
                guard let self else { return }
                connection.start(queue: self.queue)
                self.receive(connection, Data())
            }
            return try await withCheckedThrowingContinuation { continuation in
                let once = Once()
                listener.stateUpdateHandler = { [listener] state in
                    switch state {
                    case .ready:
                        if let port = listener.port?.rawValue, once.claim() {
                            continuation.resume(returning: port)
                        }
                    case let .failed(error):
                        if once.claim() {
                            continuation.resume(throwing: error)
                        }
                    default:
                        break
                    }
                }
                listener.start(queue: queue)
            }
        }

        func stop() {
            listener.cancel()
        }

        /// The headers of the first recorded request whose path starts with `prefix`.
        func headers(forPathPrefix prefix: String) -> [String: String]? {
            lock.lock(); defer { lock.unlock() }
            return seen.first { $0.path.hasPrefix(prefix) }?.headers
        }

        private func receive(_ connection: NWConnection, _ buffer: Data) {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, error in
                guard let self else { return }
                var buffer = buffer
                if let data {
                    buffer.append(data)
                }
                guard let head = String(data: buffer, encoding: .utf8)?.components(separatedBy: "\r\n\r\n"),
                      head.count > 1
                else {
                    if done || error != nil {
                        connection.cancel()
                    } else {
                        self.receive(connection, buffer)
                    }
                    return
                }
                self.record(head[0])
                let reply = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}"
                connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }

        private func record(_ head: String) {
            let lines = head.components(separatedBy: "\r\n")
            let path = lines.first?.split(separator: " ").dropFirst().first.map(String.init) ?? ""
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { continue }
                headers[line[..<colon].lowercased()] = line[line.index(after: colon)...]
                    .trimmingCharacters(in: .whitespaces)
            }
            lock.lock(); seen.append((path, headers)); lock.unlock()
        }
    }

    /// Lets a continuation be resumed exactly once from a handler that may fire more than once.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false

        func claim() -> Bool {
            lock.lock(); defer { lock.unlock() }
            if done {
                return false
            }
            done = true
            return true
        }
    }
#endif
