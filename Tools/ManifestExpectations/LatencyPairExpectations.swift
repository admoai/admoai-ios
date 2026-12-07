import Foundation

// `latencyPair` of the shared scenario manifest (@admoai/sdk-scenarios schemaVersion 9, package
// 4.3.0, mission ad-request-latency), as pure functions over URLs. Lives in the library target the
// live runner and `swift test` share, so the runner proves the claim against a real engine and the
// unit tests prove every pass and fail path offline.
//
// What the claim is: every first-party beacon the app fires for an answer ends with
// `sdk_decision_latency_ms=<n>&sdk_decision_request_id=<id>`, appended after the served URL's own
// query (before any `#fragment`), each key exactly once; the beacon is the served URL plus exactly
// that append, byte for byte (token `e` and fragment included, `expectedSend`); all beacons of one answer carry the
// same pair; two answers carry
// different ids. A key this file does not know is a failure, never ignored.

public enum LatencyPairExpectations {
    /// The keys the SDK appends to a first-party beacon. `removingTimingKeys` drops these three, by
    /// exact name, only to IDENTIFY which served beacon a recorded URL is; the claim itself is
    /// checked with `isServedPlusPair`.
    public static let latencyKey = "sdk_decision_latency_ms"
    public static let requestIdKey = "sdk_decision_request_id"
    public static let formLoadKey = "sdk_form_load_latency_ms"
    public static let timingKeys: Set<String> = [latencyKey, requestIdKey, formLoadKey]

    /// Keys of a live scenario's `latencyPair` block, of its `fire` list and of its `expect`.
    public static let blockKeys: Set<String> = ["responses", "fire", "expect"]
    public static let fireKinds: Set<String> = ["impression", "click", "custom"]
    public static let expectKeys: Set<String> = [
        "everyBeaconCarriesPair", "samePairWithinResponse", "distinctIdAcrossResponses", "engineAcceptsEveryBeacon",
    ]

    /// What one answer produced: every first-party URL its creative served for the fired beacons,
    /// and the tracking URLs the SDK put on the wire for that answer, in the order they were seen.
    public struct Response {
        public let served: [String]
        public let recorded: [String]

        public init(served: [String], recorded: [String]) {
            self.served = served
            self.recorded = recorded
        }
    }

    // MARK: Removing the keys

    /// `url` without the query pairs named exactly `sdk_decision_latency_ms`,
    /// `sdk_decision_request_id` or `sdk_form_load_latency_ms`, and without empty query segments
    /// (a served `?e=abc&` gains the pair after its trailing `&`, so the stripped form of the
    /// recorded and of the served URL both drop it). A `?` left with no query goes too. Every other
    /// character stays: the order of the other pairs, their encoding, the token `e` and any
    /// fragment. A name is the text before the first `=` of a pair, compared as is (no decoding, no
    /// case folding). For identification only: it hides lost or added empty segments, so a byte-for-byte check uses
    /// `isServedPlusPair`.
    public static func removingTimingKeys(from url: String) -> String {
        let fragmentStart = url.firstIndex(of: "#") ?? url.endIndex
        let beforeFragment = url[..<fragmentStart]
        let fragment = url[fragmentStart...]
        guard let queryStart = beforeFragment.firstIndex(of: "?") else { return url }
        let head = beforeFragment[...queryStart]
        let pairs = beforeFragment[beforeFragment.index(after: queryStart)...]
            .split(separator: "&", omittingEmptySubsequences: true)
        let kept = pairs.filter { !timingKeys.contains(pairName(of: $0)) }
        if kept.isEmpty {
            return "\(beforeFragment[..<queryStart])\(fragment)"
        }
        return "\(head)\(kept.joined(separator: "&"))\(fragment)"
    }

    private static func pairName(of pair: Substring) -> String {
        String(pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
    }

    // MARK: The block's shape

    /// Structural check of a live `latencyPair` block; every message is a refusal to judge.
    public static func shapeFailures(_ block: [String: Any]) -> [String] {
        var out: [String] = []
        for key in block.keys.sorted() where !blockKeys.contains(key) {
            out.append("latencyPair names unknown key \(key)")
        }
        if let count = block["responses"] as? Int {
            if count < 1 {
                out.append("latencyPair.responses is at least 1 (got \(count))")
            }
        } else {
            out.append("latencyPair.responses is an integer")
        }
        if let fire = block["fire"] as? [Any], !fire.isEmpty {
            for item in fire where !((item as? String).map(fireKinds.contains) ?? false) {
                out.append("latencyPair.fire names \(item), expected one of \(fireKinds.sorted())")
            }
        } else {
            out.append("latencyPair.fire is a non-empty list of \(fireKinds.sorted())")
        }
        guard let expect = block["expect"] as? [String: Any] else {
            out.append("latencyPair.expect is an object")
            return out
        }
        for key in expect.keys.sorted() where !expectKeys.contains(key) {
            out.append("latencyPair.expect names unknown key \(key)")
        }
        for key in expect.keys.sorted() where expectKeys.contains(key) && !isBoolean(expect[key]) {
            out.append("latencyPair.expect.\(key) is a boolean (got \(String(describing: expect[key]!)))")
        }
        return out
    }

    /// A JSON boolean, not a number or a string. `JSONSerialization` hands both booleans and
    /// numbers over as `NSNumber` (and `is Bool` holds for `0`/`1` too), so the check reads the
    /// number's type code: `c` for a boolean on Apple platforms and on Linux, never for a JSON number.
    private static func isBoolean(_ value: Any?) -> Bool {
        guard let number = value as? NSNumber else { return false }
        return String(cString: number.objCType) == "c"
    }

    // MARK: The pair

    /// The pair at the end of a beacon URL, or why it is not there.
    public enum Pair: Equatable {
        case found(latency: String, requestId: String)
        case invalid(String)
    }

    /// Reads the pair off the end of `url` before its fragment (the SDK puts the pair before `#`, and
    /// the fragment is kept for the byte-for-byte check): `&sdk_decision_latency_ms=<n>&sdk_decision_request_id=<id>`
    /// (the first of them after a `?` when the served URL had no query), each name once in the
    /// whole query, `<n>` a decimal integer with no sign and no leading zero, `<id>` a lowercase
    /// hyphenated UUID v4.
    public static func pair(of url: String) -> Pair {
        let body = beforeFragment(url)
        guard let queryStart = body.firstIndex(of: "?") else { return .invalid("has no query") }
        let query = body[body.index(after: queryStart)...]
        let pairs = query.split(separator: "&", omittingEmptySubsequences: false)
        let names = pairs.map(pairName(of:))
        for key in [latencyKey, requestIdKey] {
            let times = names.filter { $0 == key }.count
            if times != 1 {
                return .invalid("names \(key) \(times) times, expected once")
            }
        }
        guard names.count >= 2, names[names.count - 2] == latencyKey, names[names.count - 1] == requestIdKey else {
            return .invalid("does not end with \(latencyKey), then \(requestIdKey)")
        }
        let latency = String(pairs[pairs.count - 2].dropFirst(latencyKey.count + 1))
        let requestId = String(pairs[pairs.count - 1].dropFirst(requestIdKey.count + 1))
        guard pairs[pairs.count - 2].hasPrefix("\(latencyKey)="), pairs[pairs.count - 1].hasPrefix("\(requestIdKey)=")
        else { return .invalid("a pair has no value") }
        guard isLatency(latency)
        else { return .invalid("\(latencyKey) is \"\(latency)\", expected a decimal integer >= 0") }
        guard isRequestId(requestId) else {
            return .invalid("\(requestIdKey) is \"\(requestId)\", expected a lowercase hyphenated UUID v4")
        }
        return .found(latency: latency, requestId: requestId)
    }

    private static func beforeFragment(_ url: String) -> Substring {
        url[..<(url.firstIndex(of: "#") ?? url.endIndex)]
    }

    /// Whether the query of `url` (before its fragment) holds any of the three timing keys.
    static func holdsTimingKey(_ url: String) -> Bool {
        let body = beforeFragment(url)
        guard let queryStart = body.firstIndex(of: "?") else { return false }
        return body[body.index(after: queryStart)...]
            .split(separator: "&", omittingEmptySubsequences: true)
            .contains { timingKeys.contains(pairName(of: $0)) }
    }

    /// A test-side statement of the SDK's rule (never a call into the SDK): the URL the SDK sends
    /// for `served` when the answer measured `latency` and has request id `requestId`. A served URL
    /// that already holds a timing key goes out unchanged. Otherwise the pair is appended to the
    /// part before the first `#`: after `?` when there is no `?`, directly when the query is empty
    /// or the part ends with `&`, after an `&` otherwise; the fragment is re-attached.
    public static func expectedSend(_ served: String, latency: String, requestId: String) -> String {
        if holdsTimingKey(served) {
            return served
        }
        let fragmentStart = served.firstIndex(of: "#") ?? served.endIndex
        let body = String(served[..<fragmentStart])
        let fragment = String(served[fragmentStart...])
        let separator: String
        if let queryStart = body.firstIndex(of: "?") {
            let query = body[body.index(after: queryStart)...]
            separator = query.isEmpty || body.hasSuffix("&") ? "" : "&"
        } else {
            separator = "?"
        }
        return "\(body)\(separator)\(latencyKey)=\(latency)&\(requestIdKey)=\(requestId)\(fragment)"
    }

    /// Whether `recorded` is exactly what the SDK sends for `served`: `served` itself when it
    /// already holds a timing key, else `served` plus the exact append of the pair `recorded` carries.
    public static func isServedPlusPair(_ recorded: String, _ served: String) -> Bool {
        if holdsTimingKey(served) {
            return recorded == served
        }
        guard case let .found(latency, requestId) = pair(of: recorded) else { return false }
        return recorded == expectedSend(served, latency: latency, requestId: requestId)
    }

    /// `^(0|[1-9][0-9]*)$`
    static func isLatency(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard let first = bytes.first, bytes.allSatisfy({ (48 ... 57).contains($0) }) else { return false }
        return first != 48 || bytes.count == 1
    }

    /// `^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$`
    static func isRequestId(_ text: String) -> Bool {
        let chars = Array(text.utf8)
        guard chars.count == 36 else { return false }
        let hex = Set("0123456789abcdef".utf8)
        for (index, char) in chars.enumerated() {
            switch index {
            case 8, 13, 18, 23: if char != UInt8(ascii: "-") {
                    return false
                }
            case 14: if char != UInt8(ascii: "4") {
                    return false
                }
            case 19: if !Set("89ab".utf8).contains(char) {
                    return false
                }
            default: if !hex.contains(char) {
                    return false
                }
            }
        }
        return true
    }

    // MARK: The claims

    /// One message per failed claim of `expect` across `responses` (empty = all hold).
    /// `engineAcceptsEveryBeacon` is not here: it needs the engine's answers, not URLs.
    public static func failures(responses: [Response], expect: [String: Any]) -> [String] {
        var out: [String] = []
        var pairs: [[(latency: String, requestId: String)]] = []

        for (index, response) in responses.enumerated() {
            let label = "response \(index + 1)"
            var found: [(latency: String, requestId: String)] = []
            if response.recorded.isEmpty {
                out.append("\(label) put no tracking beacon on the wire")
            }
            let everyBeacon = expect["everyBeaconCarriesPair"] as? Bool == true
            if !response.recorded.isEmpty, response.recorded.count != response.served.count {
                out.append(
                    "\(label): \(response.recorded.count) beacons on the wire, \(response.served.count) served URLs of the beacons fired"
                )
            }
            var remaining = response.served
            for url in response.recorded {
                switch pair(of: url) {
                case let .invalid(reason):
                    if everyBeacon {
                        out.append("\(label): a beacon \(reason): \(url)")
                    } else if let at = remaining.firstIndex(of: url) {
                        remaining.remove(at: at)
                    } else {
                        out.append("\(label): a beacon without the pair is none of the served URLs: \(url)")
                    }
                case let .found(latency, requestId):
                    found.append((latency, requestId))
                    if let at = remaining.firstIndex(where: { isServedPlusPair(url, $0) }) {
                        remaining.remove(at: at)
                    } else {
                        out.append(
                            "\(label): a beacon is none of the served URLs plus the exact pair append: \(url)"
                        )
                    }
                }
            }
            pairs.append(found)
        }

        if expect["samePairWithinResponse"] as? Bool == true {
            for (index, found) in pairs.enumerated() {
                let distinct = Set(found.map { "\($0.latency)/\($0.requestId)" })
                if distinct.count > 1 {
                    out
                        .append(
                            "response \(index + 1): its beacons carry \(distinct.count) different pairs \(distinct.sorted())"
                        )
                }
            }
        }
        if expect["distinctIdAcrossResponses"] as? Bool == true {
            var seen: [String: Int] = [:]
            for (index, found) in pairs.enumerated() {
                for id in Set(found.map(\.requestId)) {
                    if let earlier = seen[id] {
                        out.append("response \(index + 1) carries the id of response \(earlier): \(id)")
                    } else {
                        seen[id] = index + 1
                    }
                }
            }
        }
        return out
    }
}
