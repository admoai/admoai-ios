import Foundation

/// How long one decision request took on the network, as the SDK measured it, and the random id
/// the SDK gave that answer. Created once per answer that decoded successfully and never changed
/// afterwards: every first-party tracking event of that answer carries the same pair.
///
/// Internal on purpose: the app never reads it, and it is never logged at any level.
struct DecisionTiming: Equatable, Sendable {
    /// Whole milliseconds from handing the request to the transport until the complete body was
    /// in memory, before it was read. Never negative.
    let latencyMs: Int64
    /// A lowercase, hyphenated UUID v4, created by the SDK for this answer only.
    let requestId: String

    static let latencyParameter = "sdk_decision_latency_ms"
    static let requestIdParameter = "sdk_decision_request_id"
    static let formLoadParameter = "sdk_form_load_latency_ms"

    /// Where the decoder finds the pair of the answer it is decoding.
    static let userInfoKey = CodingUserInfoKey(rawValue: "com.admoai.decisionTiming")!

    /// The pair for an answer whose request was handed over at `startNs` and whose body was
    /// complete at `endNs`, both read from ``MonotonicClock``.
    static func measured(startNs: UInt64, endNs: UInt64, requestId: String = newRequestId()) -> DecisionTiming {
        DecisionTiming(latencyMs: wholeMilliseconds(from: startNs, to: endNs), requestId: requestId)
    }

    /// Whole milliseconds between two monotonic readings, rounded down; zero when `end` is not
    /// after `start`.
    static func wholeMilliseconds(from startNs: UInt64, to endNs: UInt64) -> Int64 {
        guard endNs > startNs else { return 0 }
        return Int64(clamping: (endNs - startNs) / 1_000_000)
    }

    /// `UUID().uuidString` is uppercase; the engine accepts the lowercase form only.
    static func newRequestId() -> String {
        UUID().uuidString.lowercased()
    }

    /// `url` with the pair (and the form load time, when given) appended after its own query.
    /// The original characters are kept as they are, the token `e` included. A URL that already
    /// names any of these values is returned unchanged.
    func appended(to url: String, formLoadMs: Int64? = nil) -> String {
        let fragmentStart = url.firstIndex(of: "#") ?? url.endIndex
        let beforeFragment = url[..<fragmentStart]
        let fragment = url[fragmentStart...]
        if let queryStart = beforeFragment.firstIndex(of: "?") {
            let query = beforeFragment[beforeFragment.index(after: queryStart)...]
            if Self.namesTimingValue(query) {
                return url
            }
        }
        var added = "\(Self.latencyParameter)=\(latencyMs)&\(Self.requestIdParameter)=\(requestId)"
        if let formLoadMs {
            added += "&\(Self.formLoadParameter)=\(max(formLoadMs, 0))"
        }
        // The query starts at the first `?`; a later `?` belongs to a value.
        let separator = if let queryStart = beforeFragment.firstIndex(of: "?") {
            beforeFragment.index(after: queryStart) == beforeFragment.endIndex || beforeFragment.hasSuffix("&")
                ? "" : "&"
        } else {
            "?"
        }
        return "\(beforeFragment)\(separator)\(added)\(fragment)"
    }

    /// Whether `query` already carries one of the values the SDK adds, under its plain or its
    /// percent-encoded name.
    private static func namesTimingValue(_ query: Substring) -> Bool {
        let names: Set<String> = [latencyParameter, requestIdParameter, formLoadParameter]
        return query.split(separator: "&", omittingEmptySubsequences: true).contains { pair in
            let rawName = String(pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
            let name = rawName.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? rawName
            return names.contains(name)
        }
    }
}

/// Carries an answer's ``DecisionTiming`` inside a decoded model without becoming part of the
/// model's identity: two values that differ only in it are still equal, so adding it changes
/// no `==` a publisher relies on.
struct DecisionTimingTag: Equatable, Sendable {
    let timing: DecisionTiming?

    init(_ timing: DecisionTiming?) {
        self.timing = timing
    }

    /// The pair the decoder was given for the answer being decoded, if any.
    init(from decoder: Decoder) {
        self.init(decoder.userInfo[DecisionTiming.userInfoKey] as? DecisionTiming)
    }

    static func == (_: DecisionTimingTag, _: DecisionTimingTag) -> Bool {
        true
    }
}

/// The SDK's in-memory memory of recent answers, so that a URL the app fires by itself through
/// ``AdMoai/fireTracking(url:)`` can carry the pair of the one answer it came from.
///
/// Bounded and expiring, never written to disk. A URL that two remembered answers share, or that
/// no remembered answer holds, has no pair: it is fired unchanged. Shared by every copy of an
/// ``AdMoai`` value (a reference, like the view ledgers); a new `AdMoai(config:)` starts empty.
final class DecisionTimingRegistry: @unchecked Sendable {
    static let defaultCapacity = 1000
    /// 30 minutes.
    static let defaultMaxAgeNs: UInt64 = 30 * 60 * 1_000_000_000

    /// One answer's pair for a URL, and when that answer was remembered.
    private struct Association {
        let timing: DecisionTiming
        var rememberedNs: UInt64
    }

    /// At most this many distinct answers are kept per URL: two are enough to know it is shared.
    private static let associationsPerURL = 2

    private let capacity: Int
    private let maxAgeNs: UInt64
    private let now: () -> UInt64
    private let lock = NSLock()
    /// Each URL's live answers, newest last. Each one expires on its own.
    private var entries: [String: [Association]] = [:]
    /// Insertion order, oldest first, for eviction. Holds each URL once.
    private var order: [String] = []

    init(
        capacity: Int = DecisionTimingRegistry.defaultCapacity,
        maxAgeNs: UInt64 = DecisionTimingRegistry.defaultMaxAgeNs,
        now: @escaping () -> UInt64 = MonotonicClock.nowNs
    ) {
        self.capacity = max(capacity, 1)
        self.maxAgeNs = maxAgeNs
        self.now = now
    }

    /// Remembers every URL of one answer with that answer's pair.
    func remember(_ urls: [String], timing: DecisionTiming) {
        guard !urls.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        let at = now()
        for url in Set(urls) {
            if entries[url] == nil {
                order.append(url)
            } else {
                moveToNewest(url)
            }
            var live = (entries[url] ?? []).filter { !isExpired($0.rememberedNs, at: at) && $0.timing != timing }
            live.append(Association(timing: timing, rememberedNs: at))
            entries[url] = Array(live.suffix(Self.associationsPerURL))
        }
        while order.count > capacity {
            entries.removeValue(forKey: order.removeFirst())
        }
    }

    /// The pair of the one live answer that holds exactly `url`, or `nil` when none or several do.
    func timing(for url: String) -> DecisionTiming? {
        lock.lock()
        defer { lock.unlock() }
        guard let found = entries[url] else { return nil }
        let at = now()
        let live = found.filter { !isExpired($0.rememberedNs, at: at) }
        guard !live.isEmpty else {
            entries.removeValue(forKey: url)
            order.removeAll { $0 == url }
            return nil
        }
        entries[url] = live
        return live.count == 1 ? live[0].timing : nil
    }

    /// How many URLs are remembered, expired ones included until they are next looked up.
    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.count
    }

    private func isExpired(_ rememberedNs: UInt64, at nowNs: UInt64) -> Bool {
        nowNs > rememberedNs && nowNs - rememberedNs > maxAgeNs
    }

    private func moveToNewest(_ url: String) {
        order.removeAll { $0 == url }
        order.append(url)
    }
}

extension DecisionTimingTag: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// Never prints the values (BR-13), whoever prints the model that holds them.
    var description: String {
        "DecisionTimingTag(<redacted>)"
    }

    var debugDescription: String {
        description
    }

    var customMirror: Mirror {
        Mirror(self, children: [], displayStyle: .struct)
    }
}

extension DecisionTiming: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// Never prints the values (BR-13), wherever the pair is held.
    var description: String {
        "DecisionTiming(<redacted>)"
    }

    var debugDescription: String {
        description
    }

    var customMirror: Mirror {
        Mirror(self, children: [], displayStyle: .struct)
    }
}
