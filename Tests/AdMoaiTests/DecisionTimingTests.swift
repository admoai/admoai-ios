@testable import AdMoai
import Foundation
import Testing
#if canImport(OSLog)
    import OSLog
#endif

/// Every tracking event says how long its ad took to arrive — the scenarios of
/// `Sources/AdMoai/DecisionTiming.feature`, one test (or a few) per scenario.
///
/// There is no Gherkin runner in this package, so `everyScenarioHasATest` holds the binding: a
/// scenario added to the feature without an entry in `scenarios` below, or one renamed away, fails
/// the build. The scenario each test proves is named in a `// BR-n` comment.

// MARK: - Shared helpers

private let sampleTiming = DecisionTiming(latencyMs: 42, requestId: "0b9f6a52-7c1e-4d3a-8f2b-1c5d9e7a3b60")

private func pairSuffix(_ timing: DecisionTiming) -> String {
    "sdk_decision_latency_ms=\(timing.latencyMs)&sdk_decision_request_id=\(timing.requestId)"
}

/// The first-party address the engine served for `kind` in the answer tagged `tag`: a token with
/// percent-encoding, `+` and `=` in it, which the SDK must never rewrite.
private func servedURL(_ tag: String, _ kind: String) -> String {
    "https://t.example/v1/tracking?e=\(tag)%2Bab%3D%3D+cd=&k=\(kind)"
}

/// What a fired address carried after the served part: the pair, split out.
private func splitPair(_ url: String) -> (served: String, latencyMs: Int64, requestId: String)? {
    guard let cut = url.range(of: "&sdk_decision_latency_ms=", options: .backwards) else { return nil }
    let rest = url[cut.upperBound...].components(separatedBy: "&sdk_decision_request_id=")
    guard rest.count == 2, let latency = Int64(rest[0]) else { return nil }
    return (String(url[..<cut.lowerBound]), latency, rest[1])
}

private final class Dispatches: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []

    func add(_ url: String) {
        lock.lock()
        items.append(url)
        lock.unlock()
    }

    var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }

    var firstParty: [String] {
        all.filter { $0.hasPrefix("https://t.example/") }
    }
}

/// A decision answer whose first-party addresses are all derived from `tag`: two answers with
/// the same tag share every address.
private func answerBody(
    _ tag: String,
    impressionSuffix: String = "",
    pointCount: Int = 1,
    withForm: Bool = false
) -> Data {
    func item(_ key: String, _ kind: String, _ extra: String = "") -> String {
        #"{"key":"\#(key)","url":"\#(servedURL(tag, kind))\#(extra)"}"#
    }
    let extras = (1 ..< max(pointCount, 1)).map { i in
        """
        {"id":"x\(i)","name":"\(String(repeating: "Extra pin ", count: 20))\(i)","latitude":1,"longitude":1,
         "distance":\(i),"tracking":{"views":[{"key":"default","url":"https://t.example/x/\(tag)/\(i)"}]}}
        """
    }
    let points = (["""
    {"id":"p1","name":"P1","latitude":1,"longitude":1,"distance":1,"tracking":{
      "views":[\(item("default", "pview"))],"taps":[\(item("default", "ptap"))],
      "clicks":[\(item("default", "pclick"))]}}
    """] + extras).joined(separator: ",")
    let form = withForm ? """
    ,"interactiveExperience":{
      "type":"lead_generation","formId":"form_1",
      "preparedVersionId":"form_version_01KG000000000000000000V002",
      "formInstanceId":"form_instance_01KG000000000000000000N001",
      "launchUrl":"https://forms.example.invalid/launch","preparationToken":"tok",
      "expiresAt":"\(ISO8601DateFormatter().string(from: Date().addingTimeInterval(3600)))",
      "prefillAttributeKeys":[]}
    """ : ""
    return Data("""
    {"success":true,"data":[{"placement":"p","creatives":[{
      "contents":[
        {"key":"matched_points","type":"matched_points","value":[\(points)]},
        {"key":"slides","type":"slides","value":[{"slideId":"slide_1","position":1,"contents":[],
          "tracking":{"views":[\(item("slide_view", "sview"))],"clicks":[\(item("default", "sclick"))]}}]}
      ],
      "advertiser":{"id":"a"},
      "tracking":{
        "impressions":[\(item("default", "imp", impressionSuffix))],
        "clicks":[\(item("default", "click"))],
        "custom":[\(item("save", "save")),\(item("expand", "expand")),\(item("close", "close")),
                  \(item("asset_tap", "asset"))],
        "videoEvents":[\(item("start", "video"))],
        "completions":[\(item("done", "done"))],
        "thirdPartyTrackers":[
          {"trackerId":"imp","eventType":"impression","url":"https://agency.example/imp"},
          {"trackerId":"click","eventType":"click","matchType":"any","url":"https://agency.example/click"}
        ]
      }\(form)}]}]}
    """.utf8)
}

// MARK: - Binding to the feature

struct DecisionTimingFeatureTests {
    static let scenarios: Set<String> = [
        "an ad request is timed from handing it to the network until its body is complete",
        "an answer that did not arrive intact is not timed",
        "every answer gets its own request id",
        "every first-party event of an answer carries its latency and request id",
        "lead form events carry the pair of the answer that carried the form",
        "a lead form event also carries how long the form took to load",
        "an address the app fires itself carries the pair only when it belongs to one answer",
        "third-party trackers, exported requests and addresses that already hold a value are never changed",
        "the values are never logged",
        "the pair is not part of what makes two tracking models equal",
    ]

    @Test func everyScenarioHasATest() throws {
        let feature = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../Sources/AdMoai/DecisionTiming.feature")
        let text = try String(contentsOf: feature, encoding: .utf8)
        let titles = text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("Scenario:") }
            .map { $0.dropFirst("Scenario:".count).trimmingCharacters(in: .whitespaces) }
        #expect(Set(titles) == Self.scenarios)
    }
}

// MARK: - appended(to:), wholeMilliseconds, newRequestId (pure)

struct DecisionTimingUnitTests {
    static let servedURLs = [
        "https://t.example/v1/tracking?e=Zm9v%2BYmFy%3D%3D+q/r==&k=1",
        "https://t.example/v1/tracking?e=abc",
        "https://t.example/v1/tracking",
        "https://t.example/v1/tracking?e=abc&",
        "https://t.example/v1/tracking?",
    ]

    // BR-4: the served bytes come back, the pair follows after the URL's own query.
    @Test(arguments: servedURLs)
    func theServedAddressIsKeptByteForByte(url: String) {
        let result = sampleTiming.appended(to: url)
        let separator = if !url.contains("?") {
            "?"
        } else if url.firstIndex(of: "?") == url.index(before: url.endIndex) || url.hasSuffix("&") {
            ""
        } else {
            "&"
        }
        #expect(result == url + separator + pairSuffix(sampleTiming))
        #expect(result.hasPrefix(url))
        #expect(String(result.dropFirst(url.count + separator.count)) == pairSuffix(sampleTiming))
    }

    // BR-4
    @Test func aFragmentStaysAtTheEnd() {
        #expect(sampleTiming.appended(to: "https://t/x?a=1#frag") == "https://t/x?a=1&\(pairSuffix(sampleTiming))#frag")
        #expect(sampleTiming.appended(to: "https://t/x#frag") == "https://t/x?\(pairSuffix(sampleTiming))#frag")
        #expect(sampleTiming.appended(to: "https://t/x?#frag") == "https://t/x?\(pairSuffix(sampleTiming))#frag")
    }

    // BR-5b
    @Test func theFormLoadValueFollowsThePairAndIsNeverNegative() {
        let url = "https://t/x?e=1"
        #expect(sampleTiming.appended(to: url, formLoadMs: 1234)
            == "\(url)&\(pairSuffix(sampleTiming))&sdk_form_load_latency_ms=1234")
        #expect(sampleTiming.appended(to: url, formLoadMs: -5).hasSuffix("&sdk_form_load_latency_ms=0"))
        #expect(!sampleTiming.appended(to: url).contains("sdk_form_load_latency_ms"))
    }

    // BR-7
    @Test(arguments: [
        "sdk_decision_latency_ms=1", "sdk_decision_request_id=x", "sdk_form_load_latency_ms=3",
        "sdk%5Fdecision%5Flatency%5Fms=1", "sdk%5Fdecision%5Frequest%5Fid=x", "sdk%5Fform%5Fload%5Flatency%5Fms=3",
        "sdk_decision_latency_ms", "k=1&sdk_decision_request_id=x&z=2",
    ])
    func anAddressThatAlreadyNamesAValueIsLeftAlone(query: String) {
        for url in ["https://t/x?\(query)", "https://t/x?e=1&\(query)#f", "https://t/x?\(query)&e=1"] {
            #expect(sampleTiming.appended(to: url) == url)
            #expect(sampleTiming.appended(to: url, formLoadMs: 9) == url)
        }
    }

    // BR-7: a similar name is not one of ours.
    @Test func aSimilarParameterNameIsNotOneOfOurs() {
        let url = "https://t/x?my_sdk_decision_latency_ms=1"
        #expect(sampleTiming.appended(to: url) == "\(url)&\(pairSuffix(sampleTiming))")
    }

    // BR-1
    @Test func wholeMillisecondsFloorAndNeverGoNegative() {
        #expect(DecisionTiming.wholeMilliseconds(from: 1000, to: 1000 + 2_999_999) == 2)
        #expect(DecisionTiming.wholeMilliseconds(from: 1000, to: 1000 + 3_000_000) == 3)
        #expect(DecisionTiming.wholeMilliseconds(from: 1000, to: 1000 + 999_999) == 0)
        #expect(DecisionTiming.wholeMilliseconds(from: 5_000_000, to: 5_000_000) == 0)
        #expect(DecisionTiming.wholeMilliseconds(from: 9_000_000, to: 1_000_000) == 0)
        #expect(DecisionTiming.measured(startNs: 100, endNs: 300_000_100).latencyMs == 300)
        #expect(DecisionTiming.measured(startNs: 300, endNs: 100).latencyMs == 0)
    }

    // BR-3
    @Test func aRequestIdIsALowercaseHyphenatedUUIDv4AndNeverRepeats() throws {
        // NSRegularExpression, not Swift Regex: the package supports iOS 14 and Regex needs iOS 16.
        let shape = try NSRegularExpression(
            pattern: "^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$"
        )
        var seen: Set<String> = []
        for _ in 0 ..< 200 {
            let id = DecisionTiming.newRequestId()
            let whole = NSRange(id.startIndex..., in: id)
            #expect(shape.firstMatch(in: id, range: whole)?.range == whole, "not a lowercase UUID v4: \(id)")
            seen.insert(id)
        }
        #expect(seen.count == 200)
        #expect(DecisionTiming.measured(startNs: 0, endNs: 1).requestId
            != DecisionTiming.measured(startNs: 0, endNs: 1).requestId)
    }
}

// MARK: - The registry

struct DecisionTimingRegistryTests {
    private final class Ticker: @unchecked Sendable {
        var ns: UInt64 = 1_000_000_000
    }

    private let other = DecisionTiming(latencyMs: 7, requestId: "11111111-2222-4333-8444-555555555555")

    private func registry(
        capacity: Int = DecisionTimingRegistry.defaultCapacity, _ ticker: Ticker = Ticker()
    ) -> DecisionTimingRegistry {
        DecisionTimingRegistry(capacity: capacity, now: { ticker.ns })
    }

    // BR-6
    @Test func aRememberedAddressIsFoundAndAnUnknownOneIsNot() {
        let registry = registry()
        registry.remember(["https://t/a", "https://t/b"], timing: sampleTiming)
        #expect(registry.timing(for: "https://t/a") == sampleTiming)
        #expect(registry.timing(for: "https://t/b") == sampleTiming)
        #expect(registry.timing(for: "https://t/c") == nil)
        #expect(registry.timing(for: "https://t/a?x=1") == nil, "only the exact address matches")
    }

    // BR-6
    @Test func anAddressTwoAnswersShareHasNoPair() {
        let registry = registry()
        registry.remember(["https://t/shared", "https://t/only-1"], timing: sampleTiming)
        registry.remember(["https://t/shared", "https://t/only-2"], timing: other)
        #expect(registry.timing(for: "https://t/shared") == nil)
        #expect(registry.timing(for: "https://t/only-1") == sampleTiming)
        #expect(registry.timing(for: "https://t/only-2") == other)
        // A third answer does not make it unambiguous again.
        registry.remember(["https://t/shared"], timing: DecisionTiming(latencyMs: 1, requestId: "x"))
        #expect(registry.timing(for: "https://t/shared") == nil)
    }

    // BR-6
    @Test func theSameAnswerRememberedTwiceIsStillFound() {
        let registry = registry()
        registry.remember(["https://t/a", "https://t/a"], timing: sampleTiming)
        registry.remember(["https://t/a"], timing: sampleTiming)
        #expect(registry.timing(for: "https://t/a") == sampleTiming)
        #expect(registry.count == 1)
    }

    // BR-6
    @Test func anAddressExpiresAfterThirtyMinutes() {
        let ticker = Ticker()
        let registry = registry(ticker)
        registry.remember(["https://t/a"], timing: sampleTiming)
        ticker.ns += DecisionTimingRegistry.defaultMaxAgeNs
        #expect(registry.timing(for: "https://t/a") == sampleTiming, "exactly 30 minutes is still live")
        ticker.ns += 1
        #expect(registry.timing(for: "https://t/a") == nil, "just over 30 minutes is gone")
        #expect(registry.count == 0)
        #expect(DecisionTimingRegistry.defaultMaxAgeNs == 30 * 60 * 1_000_000_000)
    }

    // BR-6
    @Test func justUnderThirtyMinutesIsStillFound() {
        let ticker = Ticker()
        let registry = registry(ticker)
        registry.remember(["https://t/a"], timing: sampleTiming)
        ticker.ns += DecisionTimingRegistry.defaultMaxAgeNs - 1
        #expect(registry.timing(for: "https://t/a") == sampleTiming)
    }

    // BR-6: each answer's association expires on its own; the remaining live one is found again.
    @Test func whenOneOfTwoAnswersExpiresTheOtherOnesPairIsFound() {
        let ticker = Ticker()
        let registry = registry(ticker)
        let minute: UInt64 = 60 * 1_000_000_000
        registry.remember(["https://t/a"], timing: sampleTiming)
        ticker.ns += 20 * minute
        registry.remember(["https://t/a"], timing: other)
        ticker.ns += 5 * minute
        #expect(registry.timing(for: "https://t/a") == nil, "two live answers: unchanged")
        ticker.ns += 6 * minute
        #expect(registry.timing(for: "https://t/a") == other, "the first answer expired at minute 30")
        ticker.ns += 20 * minute
        #expect(registry.timing(for: "https://t/a") == nil, "the second expired at minute 50")
    }

    // BR-4: a `?` inside the query belongs to a value; only the first one starts the query.
    @Test func aQuestionMarkInsideTheQueryIsPartOfAValue() {
        let url = "https://t/v1/tracking?e=abc?"
        #expect(sampleTiming.appended(to: url) == url + "&" + pairSuffix(sampleTiming))
    }

    // BR-6: an expired address can be remembered again by a later answer, without ambiguity.
    @Test func anExpiredAddressIsReplacedByALaterAnswerNotMarkedShared() {
        let ticker = Ticker()
        let registry = registry(ticker)
        registry.remember(["https://t/a"], timing: sampleTiming)
        ticker.ns += DecisionTimingRegistry.defaultMaxAgeNs + 1
        registry.remember(["https://t/a"], timing: other)
        #expect(registry.timing(for: "https://t/a") == other)
    }

    // BR-6
    @Test func theOldestAddressIsEvictedPastTheCapacity() {
        let registry = registry(capacity: 3)
        for name in ["a", "b", "c", "d"] {
            registry.remember(["https://t/\(name)"], timing: sampleTiming)
        }
        #expect(registry.timing(for: "https://t/a") == nil)
        #expect(["b", "c", "d"].allSatisfy { registry.timing(for: "https://t/\($0)") == sampleTiming })
        #expect(registry.count == 3)
        #expect(DecisionTimingRegistry.defaultCapacity == 1000)
    }

    // BR-6
    @Test func oneAnswerLargerThanTheCapacityKeepsItsNewestAddresses() {
        let registry = registry(capacity: 2)
        registry.remember(["https://t/a"], timing: sampleTiming)
        registry.remember(["https://t/b", "https://t/c", "https://t/d"], timing: other)
        #expect(registry.count == 2)
        #expect(registry.timing(for: "https://t/a") == nil)
    }
}

// MARK: - Equality and logging (pure)

struct DecisionTimingIdentityTests {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String, timing: DecisionTiming?) throws -> T {
        let decoder = JSONDecoder()
        if let timing {
            decoder.userInfo[DecisionTiming.userInfoKey] = timing
        }
        return try decoder.decode(type, from: Data(json.utf8))
    }

    private let other = DecisionTiming(latencyMs: 7391, requestId: "99999999-aaaa-4bbb-8ccc-dddddddddddd")

    // Equality
    @Test func twoModelsThatDifferOnlyInThePairAreEqual() throws {
        let points = #"{"views":[{"key":"default","url":"https://t/v"}],"taps":[],"clicks":null}"#
        let a = try decode(MatchedPointTracking.self, points, timing: sampleTiming)
        let b = try decode(MatchedPointTracking.self, points, timing: other)
        #expect(a.timingTag.timing == sampleTiming)
        #expect(b.timingTag.timing == other)
        #expect(a == b)

        let slides = #"{"views":[{"key":"slide_view","url":"https://t/v"}],"clicks":[]}"#
        let c = try decode(SlideTracking.self, slides, timing: sampleTiming)
        let d = try decode(SlideTracking.self, slides, timing: other)
        let plain = try decode(SlideTracking.self, slides, timing: nil)
        #expect(c.timingTag.timing == sampleTiming)
        #expect(c == d)
        #expect(c == plain)
        #expect(plain.timingTag.timing == nil)

        let different = try decode(MatchedPointTracking.self, #"{"views":[{"key":"default","url":"https://t/other"}]}"#,
                                   timing: sampleTiming)
        #expect(a != different, "beacons that differ still make the models differ")
    }

    // Equality
    @Test func twoLeadFormsThatDifferOnlyInThePairAreEqual() {
        func form(_ timing: DecisionTiming?) -> LeadGenerationExperience {
            LeadGenerationExperience(
                formId: "form_1", preparedVersionId: "form_version_01KG000000000000000000V002",
                formInstanceId: "form_instance_01KG000000000000000000N001",
                launchUrl: URL(string: "https://forms.example.invalid/launch")!,
                expiresAt: Date(timeIntervalSince1970: 1_800_000_000), prefillAttributeKeys: [],
                preparationToken: "tok", timingTag: DecisionTimingTag(timing)
            )
        }
        #expect(form(sampleTiming) == form(other))
        #expect(form(sampleTiming) == form(nil))
    }

    // BR-13
    @Test func theValuesNeverShowWhenAModelIsPrinted() throws {
        let points = #"{"views":[{"key":"default","url":"https://t/v"}]}"#
        let tracking = try decode(MatchedPointTracking.self, points, timing: other)
        let tag = DecisionTimingTag(other)
        var dumped = ""
        dump(tracking, to: &dumped)
        let outputs = [
            "\(tag)", String(describing: tag), String(reflecting: tag), "\(tracking)", String(reflecting: tracking),
            dumped,
        ]
        for output in outputs {
            #expect(!output.contains(other.requestId), "the request id was printed")
            #expect(!output.contains("7391"), "the latency was printed")
            #expect(!output.contains("sdk_decision"))
        }
        #expect(String(describing: tag).contains("redacted"))
        var dumpedPair = ""
        dump(other, to: &dumpedPair)
        for output in [dumpedPair, "\(other)", String(reflecting: other)] {
            #expect(!output.contains(other.requestId), "the bare pair printed its id")
            #expect(!output.contains("7391"), "the bare pair printed its latency")
        }
    }
}

// MARK: - Lead form events (unit)

@MainActor
struct DecisionTimingLeadFormTrackingTests {
    private final class Attempts: @unchecked Sendable {
        private let lock = NSLock()
        private var urls: [URL] = []
        private var outcomes: [Bool]

        init(outcomes: [Bool] = []) {
            self.outcomes = outcomes
        }

        var all: [URL] {
            lock.lock()
            defer { lock.unlock() }
            return urls
        }

        func send(_ url: URL, _ done: @escaping @Sendable (Bool) -> Void) {
            lock.lock()
            urls.append(url)
            let outcome = outcomes.isEmpty ? true : outcomes.removeFirst()
            lock.unlock()
            done(outcome)
        }
    }

    private static let open = URL(string: "https://api.example.invalid/track?e=a%2Bb%3D%3D&t=open")!
    private static let start = URL(string: "https://api.example.invalid/track?t=start")!

    private func makeTracking(_ attempts: Attempts, timing: DecisionTiming?) -> LeadFormTracking {
        let tracking = LeadFormTracking(
            send: { attempts.send($0, $1) },
            timing: timing,
            retryDelaysMs: [5, 5],
            logger: Logger(subsystem: "test", category: "DecisionTimingLeadFormTrackingTests")
        )
        tracking.activated(events: [.formOpen: Self.open, .formStart: Self.start])
        return tracking
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0 ..< 400 where !condition() {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    // BR-5, BR-5b
    @Test func everyEventCarriesThePairAndTheFormLoadValue() async {
        let attempts = Attempts()
        let tracking = makeTracking(attempts, timing: sampleTiming)
        tracking.formLoaded(ms: 1234)
        tracking.event(.formOpen)
        tracking.event(.formStart)
        await waitUntil { attempts.all.count == 2 }
        let sent = Set(attempts.all.map(\.absoluteString))
        #expect(sent == [
            "\(Self.open.absoluteString)&\(pairSuffix(sampleTiming))&sdk_form_load_latency_ms=1234",
            "\(Self.start.absoluteString)&\(pairSuffix(sampleTiming))&sdk_form_load_latency_ms=1234",
        ])
    }

    // BR-5: a retry never changes the address.
    @Test func everyRetryOfAFailingSendCarriesTheIdenticalAddress() async {
        let attempts = Attempts(outcomes: [false, false, true])
        let tracking = makeTracking(attempts, timing: sampleTiming)
        tracking.formLoaded(ms: 80)
        tracking.event(.formOpen)
        await waitUntil { attempts.all.count == 3 }
        let expected =
            URL(string: "\(Self.open.absoluteString)&\(pairSuffix(sampleTiming))&sdk_form_load_latency_ms=80")!
        #expect(attempts.all == [expected, expected, expected])
    }

    // BR-5b: a form that never reached `prepared`.
    @Test func withoutAFormLoadValueOnlyThePairIsSent() async {
        let attempts = Attempts()
        let tracking = makeTracking(attempts, timing: sampleTiming)
        tracking.event(.formOpen)
        await waitUntil { attempts.all.count == 1 }
        #expect(attempts.all.map(\.absoluteString) == ["\(Self.open.absoluteString)&\(pairSuffix(sampleTiming))"])
    }

    // BR-5: no pair, no change — even when the page reported a load time.
    @Test func withNoPairTheAddressIsUnchanged() async {
        let attempts = Attempts()
        let tracking = makeTracking(attempts, timing: nil)
        tracking.formLoaded(ms: 500)
        tracking.event(.formOpen)
        await waitUntil { attempts.all.count == 1 }
        #expect(attempts.all == [Self.open])
    }

    // BR-5b: a reload starts a new measurement.
    @Test func startingAnotherLoadClearsTheEarlierFormLoadValue() async {
        let attempts = Attempts()
        let tracking = makeTracking(attempts, timing: sampleTiming)
        tracking.formLoaded(ms: 1234)
        tracking.formLoadStarted()
        tracking.event(.formOpen)
        await waitUntil { attempts.all.count == 1 }
        #expect(attempts.all.map(\.absoluteString) == ["\(Self.open.absoluteString)&\(pairSuffix(sampleTiming))"])
    }

    // BR-7
    @Test func anAddressThatAlreadyHoldsAValueIsSentUnchanged() async {
        let attempts = Attempts()
        let own = URL(string: "https://api.example.invalid/track?sdk_decision_request_id=abc")!
        let tracking = LeadFormTracking(
            send: { attempts.send($0, $1) }, timing: sampleTiming, retryDelaysMs: [5],
            logger: Logger(subsystem: "test", category: "DecisionTimingLeadFormTrackingTests")
        )
        tracking.activated(events: [.formOpen: own])
        tracking.formLoaded(ms: 10)
        tracking.event(.formOpen)
        await waitUntil { attempts.all.count == 1 }
        #expect(attempts.all == [own])
    }
}

// MARK: - Lead form through the controller

@MainActor
struct DecisionTimingLeadFormControllerTests {
    private static let instanceId = "form_instance_01KG000000000000000000N001"
    private static let activationURL = "https://api.example.invalid/track?t=a"

    private final class Transport: LeadFormTransport {
        var onMessage: ((String) -> Void)?
        var onLoadFailed: ((LeadFormLoadFailure) -> Void)?
        var onCommit: (() -> Void)?

        func load(_: URL) {
            onCommit?()
        }

        func send(_: String) {}
        func teardown() {}
    }

    private final class Delegate: LeadFormControllerDelegate {
        func leadFormController(_: LeadFormController, didChange _: LeadFormState) {}
        func leadFormControllerDidRequestClose(_: LeadFormController) {}
        func leadFormController(_: LeadFormController, openExternalURL _: URL, purpose _: LeadFormLinkPurpose) {}
    }

    private final class Ticker {
        var ns: UInt64 = 5_000_000_000_000
    }

    private final class Fired: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String] = []

        func add(_ url: URL) {
            lock.lock()
            items.append(url.absoluteString)
            lock.unlock()
        }

        var urls: [String] {
            lock.lock()
            defer { lock.unlock() }
            return items
        }
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async {
        for _ in 0 ..< 400 where !condition() {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    private func runForm(timing: DecisionTiming?, loadTakesNs: UInt64,
                         pageReloadsItself: Bool = false) async -> [String]
    {
        let transport = Transport()
        let delegate = Delegate()
        let ticker = Ticker()
        let fired = Fired()
        let experience = LeadGenerationExperience(
            formId: "form_1", preparedVersionId: "form_version_01KG000000000000000000V002",
            formInstanceId: Self.instanceId, launchUrl: URL(string: "https://forms.example.invalid/launch?x=1")!,
            expiresAt: Date().addingTimeInterval(3600), prefillAttributeKeys: [.email],
            preparationToken: "tok", timingTag: DecisionTimingTag(timing)
        )
        let controller = LeadFormController(
            experience: experience, presentation: .fullScreen, transport: transport,
            logger: Logger(subsystem: "test", category: "DecisionTimingLeadFormControllerTests"),
            monotonicNowNs: { ticker.ns },
            fireTracking: { url, done in
                fired.add(url)
                done(true)
            },
            retryDelaysMs: [5, 5]
        )
        controller.delegate = delegate
        func runtime(_ type: String, _ payload: [String: JSONValue] = [:]) {
            let text = try? BridgeEnvelope(
                type: type, instanceId: Self.instanceId, channel: controller.channel, payload: payload
            ).encoded()
            transport.onMessage?(text ?? "")
        }
        controller.open()
        runtime("bridge_ready", ["runtimeVersion": .string("1.0.0"), "bridgeVersion": .string("1")])
        ticker.ns += loadTakesNs
        runtime("prepared", ["preparedVersionId": .string("form_version_01KG000000000000000000V002")])
        if pageReloadsItself {
            // The page reloads by itself before activation and prepares again.
            runtime("bridge_ready", ["runtimeVersion": .string("1.0.0"), "bridgeVersion": .string("1")])
            ticker.ns += 2_000_000_000
            runtime("prepared", ["preparedVersionId": .string("form_version_01KG000000000000000000V002")])
        }
        // Time that passes after `prepared` is not part of the form load.
        ticker.ns += 9_000_000_000
        runtime("activated", [
            "formVersionId": .string("form_version_01KG000000000000000000V003"),
            "requestedAttributeKeys": .array([.string("email")]),
            "events": .array([.object(["name": .string("form_open"), "url": .string(Self.activationURL)])]),
        ])
        runtime("prefill_applied")
        controller.surfaceDidBecomeVisible()
        runtime("event", ["name": .string("form_open")])
        await waitUntil { fired.urls.count == 1 }
        return fired.urls
    }

    // BR-5b
    @Test func theFormLoadValueIsTheTimeFromTheLoadStartToPrepared() async {
        let urls = await runForm(timing: sampleTiming, loadTakesNs: 1_234_567_890)
        #expect(urls == ["\(Self.activationURL)&\(pairSuffix(sampleTiming))&sdk_form_load_latency_ms=1234"])
    }

    // BR-5b: when the page reloads by itself, the start of that load is unknown, and the earlier
    // load's time is never reported for it.
    @Test func aPageThatReloadsItselfReportsNoFormLoadValue() async {
        let urls = await runForm(timing: sampleTiming, loadTakesNs: 1_234_567_890, pageReloadsItself: true)
        #expect(urls == ["\(Self.activationURL)&\(pairSuffix(sampleTiming))"])
    }

    // BR-5
    @Test func aFormFromNoTimedAnswerFiresItsAddressUnchanged() async {
        let urls = await runForm(timing: nil, loadTakesNs: 1_234_567_890)
        #expect(urls == [Self.activationURL])
    }
}

// MARK: - Through requestAds

extension MockNetworkTests {
    struct DecisionTimingAnswerTests {
        private func sdk() -> AdMoai {
            AdMoai(config: MockURLProtocol.config(apiVersion: "2025-11-01"))
        }

        private func request(_ sdk: AdMoai) -> DecisionRequest {
            sdk.createRequestBuilder().addPlacement(key: "p").build()
        }

        private func creative(of sdk: AdMoai, tag: String, withForm: Bool = false,
                              impressionSuffix: String = "") async throws -> Creative
        {
            MockURLProtocol.reset(stub: .init(
                statusCode: 200, body: answerBody(tag, impressionSuffix: impressionSuffix, withForm: withForm)
            ))
            let response = try await sdk.requestAds(request(sdk))
            return try #require(response.body.data?.first?.creatives?.first)
        }

        private func settle() async throws {
            try await Task.sleep(nanoseconds: 300_000_000)
        }

        // BR-3
        @Test func everyAnswerHasItsOwnRequestIdAndItsOwnBeacons() async throws {
            let sdk = sdk()
            let first = try await creative(of: sdk, tag: "one")
            let second = try await creative(of: sdk, tag: "two")
            let a = try #require(first.tracking.timingTag.timing)
            let b = try #require(second.tracking.timingTag.timing)
            #expect(a.requestId != b.requestId)
            #expect(a.latencyMs >= 0 && b.latencyMs >= 0)

            let log = Dispatches()
            sdk.beaconSession.observeDispatches { log.add($0.url?.absoluteString ?? "") }
            defer { sdk.beaconSession.observeDispatches(nil) }
            sdk.fireImpression(tracking: first.tracking)
            sdk.fireImpression(tracking: second.tracking)
            let sent = log.firstParty
            #expect(sent == [
                a.appended(to: servedURL("one", "imp")),
                b.appended(to: servedURL("two", "imp")),
            ])
        }

        // BR-4
        @Test func everyTypedHelperCarriesThePairOfItsAnswer() async throws {
            let sdk = sdk()
            let creative = try await creative(of: sdk, tag: "a")
            let timing = try #require(creative.tracking.timingTag.timing)
            let log = Dispatches()
            sdk.beaconSession.observeDispatches { log.add($0.url?.absoluteString ?? "") }
            defer { sdk.beaconSession.observeDispatches(nil) }
            let tracking = creative.tracking
            let point = try #require(creative.matchedPoints.first)
            let slide = try #require(creative.slides.first)

            sdk.fireImpression(tracking: tracking)
            sdk.fireClick(tracking: tracking)
            sdk.fireCustomEvent(tracking: tracking, key: "save")
            sdk.fireExpand(tracking: tracking)
            sdk.fireClose(tracking: tracking)
            sdk.fireAssetTap(tracking: tracking)
            sdk.fireVideoEvent(tracking: tracking, key: "start")
            sdk.fireCompletion(tracking: tracking, key: "done")
            sdk.trackPointViews([point])
            sdk.trackPointTap(point)
            sdk.trackPointClick(point)
            sdk.trackSlideViews([slide])
            sdk.trackSlideClick(slide, in: creative)

            let kinds = ["imp", "click", "save", "expand", "close", "asset", "video", "done",
                         "pview", "ptap", "pclick", "sview", "sclick"]
            let sent = log.firstParty
            #expect(sent == kinds.map { timing.appended(to: servedURL("a", $0)) })
            for url in sent {
                let pair = try #require(splitPair(url), "no pair on \(url)")
                #expect(pair.latencyMs == timing.latencyMs)
                #expect(pair.requestId == timing.requestId)
                #expect(servedURL("a", "imp").contains("e=a%2Bab%3D%3D+cd=&k="))
                #expect(pair.served.hasPrefix("https://t.example/v1/tracking?e=a%2Bab%3D%3D+cd=&k="))
            }
        }

        // BR-4: a single pin and a slide's bulk form carry it too.
        @Test func singleAndBulkFormsOfPinsAndSlidesCarryIt() async throws {
            let sdk = sdk()
            let creative = try await creative(of: sdk, tag: "a")
            let timing = try #require(creative.tracking.timingTag.timing)
            let log = Dispatches()
            sdk.beaconSession.observeDispatches { log.add($0.url?.absoluteString ?? "") }
            defer { sdk.beaconSession.observeDispatches(nil) }
            try sdk.trackPointView(#require(creative.matchedPoints.first))
            try sdk.trackSlideView(#require(creative.slides.first))
            #expect(log.firstParty == [
                timing.appended(to: servedURL("a", "pview")),
                timing.appended(to: servedURL("a", "sview")),
            ])
        }

        // BR-4: dedupe is unchanged and keyed by the original address.
        @Test func pinViewDedupeStillFiresOncePerAddressAndKeepsTheOriginalAsKey() async throws {
            let sdk = sdk()
            let creative = try await creative(of: sdk, tag: "a")
            let point = try #require(creative.matchedPoints.first)
            let log = Dispatches()
            sdk.beaconSession.observeDispatches { log.add($0.url?.absoluteString ?? "") }
            defer { sdk.beaconSession.observeDispatches(nil) }
            sdk.trackPointViews([point])
            sdk.trackPointView(point)
            sdk.trackPointViews([point])
            #expect(log.firstParty.count == 1)
            let timing = try #require(creative.tracking.timingTag.timing)
            #expect(!sdk.pinViewLedger.claim(servedURL("a", "pview")), "the ledger holds the served address")
            #expect(sdk.pinViewLedger.claim(timing.appended(to: servedURL("a", "pview"))),
                    "the ledger never saw the address with the pair on it")
        }

        // BR-2
        @Test func anAnswerThatDidNotArriveIntactIsNotRemembered() async throws {
            let cases: [(String, MockURLProtocol.Stub)] = [
                ("400", .init(statusCode: 400, body: Data(#"{"success":false}"#.utf8))),
                ("404", .init(statusCode: 404, body: Data("{}".utf8))),
                (
                    "422",
                    .init(statusCode: 422, body: Data(#"{"success":false,"errors":[{"code":1,"message":"m"}]}"#.utf8))
                ),
                ("500", .init(statusCode: 500, body: Data("{}".utf8))),
                ("503", .init(statusCode: 503, body: Data("{}".utf8))),
                ("network error", .init(errorHosts: ["api.mock.admoai.com"])),
                ("undecodable body", .init(statusCode: 200, body: Data("[]".utf8))),
                ("not JSON", .init(statusCode: 200, body: Data("<html>".utf8))),
            ]
            for (name, stub) in cases {
                let sdk = sdk()
                MockURLProtocol.reset(stub: stub)
                await #expect(throws: (any Error).self, "\(name) must still throw") {
                    _ = try await sdk.requestAds(request(sdk))
                }
                #expect(sdk.decisionTimings.count == 0, "\(name) left a pair behind")
            }
        }

        // BR-2
        @Test func aTimeoutOrACancellationMeasuresNothing() async throws {
            for code in [URLError.Code.timedOut, .cancelled] {
                DelayedURLProtocol.configure(delayMs: 10, body: Data(), failure: code)
                let sdk = AdMoai(config: DelayedURLProtocol.config())
                await #expect(throws: (any Error).self) {
                    _ = try await sdk.requestAds(request(sdk))
                }
                #expect(sdk.decisionTimings.count == 0)
            }
        }

        // BR-2
        @Test func aCancelledTaskMeasuresNothing() async throws {
            DelayedURLProtocol.configure(delayMs: 700, body: answerBody("late"))
            let sdk = AdMoai(config: DelayedURLProtocol.config())
            let request = request(sdk)
            let task = Task { _ = try await sdk.requestAds(request) }
            try await Task.sleep(nanoseconds: 80_000_000)
            task.cancel()
            let result = await task.result
            if case .success = result {
                Issue.record("a cancelled request returned an answer")
            }
            #expect(sdk.decisionTimings.count == 0)
        }

        // BR-2, positive control: a successful answer is remembered.
        @Test func aSuccessfulAnswerIsRemembered() async throws {
            let sdk = sdk()
            _ = try await creative(of: sdk, tag: "a")
            #expect(sdk.decisionTimings.count > 0)
        }

        // BR-6
        @Test func fireTrackingCarriesThePairOnlyForAnAddressOfOneAnswer() async throws {
            let sdk = sdk()
            let creative = try await creative(of: sdk, tag: "a")
            let timing = try #require(creative.tracking.timingTag.timing)
            let log = Dispatches()
            sdk.beaconSession.observeDispatches { log.add($0.url?.absoluteString ?? "") }
            defer { sdk.beaconSession.observeDispatches(nil) }
            let unknown = "https://t.example/v1/tracking?e=unknown"
            sdk.fireTracking(url: servedURL("a", "imp"))
            sdk.fireTracking(url: servedURL("a", "sclick"))
            sdk.fireTracking(url: unknown)
            #expect(log.firstParty == [
                timing.appended(to: servedURL("a", "imp")),
                timing.appended(to: servedURL("a", "sclick")),
                unknown,
            ])
        }

        // BR-6
        @Test func fireTrackingOfAnAddressTwoAnswersShareIsFiredUnchanged() async throws {
            let sdk = sdk()
            _ = try await creative(of: sdk, tag: "same")
            _ = try await creative(of: sdk, tag: "same")
            let log = Dispatches()
            sdk.beaconSession.observeDispatches { log.add($0.url?.absoluteString ?? "") }
            defer { sdk.beaconSession.observeDispatches(nil) }
            sdk.fireTracking(url: servedURL("same", "imp"))
            #expect(log.firstParty == [servedURL("same", "imp")])
        }

        // BR-6: another SDK instance starts with no memory.
        @Test func aNewSDKInstanceRemembersNothing() async throws {
            let first = sdk()
            _ = try await creative(of: first, tag: "a")
            let second = sdk()
            let log = Dispatches()
            second.beaconSession.observeDispatches { log.add($0.url?.absoluteString ?? "") }
            defer { second.beaconSession.observeDispatches(nil) }
            second.fireTracking(url: servedURL("a", "imp"))
            #expect(log.firstParty == [servedURL("a", "imp")])
        }

        // BR-7
        @Test func thirdPartyTrackersAreSentExactlyAsConfigured() async throws {
            let sdk = sdk()
            let creative = try await creative(of: sdk, tag: "a")
            sdk.fireImpression(tracking: creative.tracking)
            sdk.fireClick(tracking: creative.tracking)
            await MockURLProtocol.waitForRequests(5)
            try await settle()
            let agency = MockURLProtocol.capturedRequests
                .compactMap { $0.url?.absoluteString }
                .filter { $0.hasPrefix("https://agency.example/") }
            #expect(Set(agency) == ["https://agency.example/imp", "https://agency.example/click"])
            #expect(agency.count == 2)
        }

        // BR-7
        @Test func theExportedRequestCarriesNoTimingValue() async throws {
            let sdk = sdk()
            _ = try await creative(of: sdk, tag: "a")
            let http = try sdk.getHttpRequest(request(sdk))
            let everything = http.path
                + (http.headers ?? [:]).map { "\($0.key)=\($0.value)" }.joined()
                + String(decoding: http.body ?? Data(), as: UTF8.self)
            #expect(!everything.contains("sdk_decision"))
            #expect(!everything.contains("sdk_form_load"))
        }

        // BR-7
        @Test func anAddressThatAlreadyHoldsAValueIsFiredUnchanged() async throws {
            let sdk = sdk()
            let creative = try await creative(
                of: sdk, tag: "a", impressionSuffix: "&sdk_decision_request_id=preexisting"
            )
            let log = Dispatches()
            sdk.beaconSession.observeDispatches { log.add($0.url?.absoluteString ?? "") }
            defer { sdk.beaconSession.observeDispatches(nil) }
            sdk.fireImpression(tracking: creative.tracking)
            sdk.fireTracking(url: servedURL("a", "imp") + "&sdk_decision_request_id=preexisting")
            #expect(log.firstParty == [
                servedURL("a", "imp") + "&sdk_decision_request_id=preexisting",
                servedURL("a", "imp") + "&sdk_decision_request_id=preexisting",
            ])
        }

        // BR-5: the form's descriptor carries the pair of the answer that brought it.
        @Test func aLeadFormDescriptorCarriesThePairOfItsAnswer() async throws {
            let sdk = sdk()
            let creative = try await creative(of: sdk, tag: "a", withForm: true)
            guard case let .leadGeneration(experience)? = creative.interactiveExperience else {
                Issue.record("the form did not decode")
                return
            }
            let timing = try #require(creative.tracking.timingTag.timing)
            #expect(experience.timingTag.timing == timing)
        }
    }

    // BR-1
    struct DecisionTimingLatencyTests {
        private func creative(_ sdk: AdMoai) async throws -> Creative {
            let request = sdk.createRequestBuilder().addPlacement(key: "p").build()
            let response = try await sdk.requestAds(request)
            return try #require(response.body.data?.first?.creatives?.first)
        }

        @Test func aBodyThatArrivesLateIsMeasuredUpToItsLastByte() async throws {
            DelayedURLProtocol.configure(delayMs: 300, body: answerBody("a"))
            let creative = try await creative(AdMoai(config: DelayedURLProtocol.config()))
            let timing = try #require(creative.tracking.timingTag.timing)
            #expect(timing.latencyMs >= 290, "the 300 ms the body took is part of the latency, got \(timing.latencyMs)")
            #expect(timing.latencyMs < 3000)
        }

        @Test func theTimeSpentReadingTheBodyIsNotPartOfTheLatency() async throws {
            let body = answerBody("big", pointCount: 4000)
            #expect(body.count > 1_000_000, "the body must be big enough for decoding to take real work")
            DelayedURLProtocol.configure(delayMs: 0, body: body)
            let sdk = AdMoai(config: DelayedURLProtocol.config())
            let creative = try await creative(sdk)
            #expect(creative.matchedPoints.count == 4000)
            let timing = try #require(creative.tracking.timingTag.timing)
            #expect(timing.latencyMs < 250, "no network delay: decoding must not show up, got \(timing.latencyMs)")
        }
    }
}
