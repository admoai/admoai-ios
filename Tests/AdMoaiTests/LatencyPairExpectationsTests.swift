import Foundation
import ManifestExpectations
import Testing

/// `latencyPair` of the shared scenario manifest (schemaVersion 9), offline: the pure checks the
/// live runner (`journey-e2e`) runs against a real engine, over hand-written URLs.
struct LatencyPairExpectationsTests {
    private let idA = "0b9f6a52-7c1e-4d3a-8f2b-1c5d9e7a3b60"
    private let idB = "5d1c2e7a-9b34-4a6f-b8d0-3e4f5a6b7c8d"
    private let everything: [String: Any] = [
        "everyBeaconCarriesPair": true, "samePairWithinResponse": true,
        "distinctIdAcrossResponses": true, "engineAcceptsEveryBeacon": true,
    ]

    private func served(_ kind: String, _ tag: String) -> String {
        "https://t.example/v1/tracking?e=\(tag)%2Bab%3D%3D+cd=&k=\(kind)"
    }

    private func pair(_ url: String, _ latency: String = "42", _ id: String) -> String {
        "\(url)&sdk_decision_latency_ms=\(latency)&sdk_decision_request_id=\(id)"
    }

    private func response(_ tag: String, latency: String = "42", id: String) -> LatencyPairExpectations.Response {
        let urls = [served("i", tag), served("c", tag)]
        return .init(served: urls, recorded: urls.map { pair($0, latency, id) })
    }

    private func failures(_ responses: [LatencyPairExpectations.Response]) -> [String] {
        LatencyPairExpectations.failures(responses: responses, expect: everything)
    }

    @Test func aGoodPairOnEveryBeaconOfTwoAnswersHolds() {
        #expect(failures([response("a", id: idA), response("b", latency: "0", id: idB)]).isEmpty)
    }

    @Test func aServedURLWithoutAQueryGainsTheQuestionMark() {
        let url = "https://t.example/v1/tracking/abc"
        let one = LatencyPairExpectations.Response(
            served: [url], recorded: ["\(url)?sdk_decision_latency_ms=7&sdk_decision_request_id=\(idA)"]
        )
        #expect(failures([one]).isEmpty)
    }

    @Test func aServedURLEndingInAnAmpersandHolds() {
        let url = "https://t/v1/tracking?e=abc&"
        let one = LatencyPairExpectations.Response(
            served: [url], recorded: ["\(url)sdk_decision_latency_ms=42&sdk_decision_request_id=\(idA)"]
        )
        #expect(failures([one]).isEmpty)
        #expect(LatencyPairExpectations.removingTimingKeys(from: one.recorded[0]) == "https://t/v1/tracking?e=abc")
        #expect(LatencyPairExpectations.removingTimingKeys(from: url) == "https://t/v1/tracking?e=abc")
    }

    @Test func theBeaconsOnTheWireAreTheServedOnesAsAMultiset() {
        let impression = served("i", "a")
        let click = served("c", "a")
        let twice = LatencyPairExpectations.Response(
            served: [impression, click], recorded: [pair(impression, "42", idA), pair(impression, "42", idA)]
        )
        #expect(!failures([twice]).isEmpty)
        // Whatever the value of everyBeaconCarriesPair.
        #expect(!LatencyPairExpectations.failures(responses: [twice], expect: ["samePairWithinResponse": true]).isEmpty)
        let reordered = LatencyPairExpectations.Response(
            served: [impression, click], recorded: [pair(click, "42", idA), pair(impression, "42", idA)]
        )
        #expect(failures([reordered]).isEmpty)
        let extra = LatencyPairExpectations.Response(
            served: [impression], recorded: [pair(impression, "42", idA), pair(impression, "42", idA)]
        )
        #expect(!failures([extra]).isEmpty)
    }

    @Test func aMissingKeyFails() {
        let url = served("i", "a")
        let noId = LatencyPairExpectations.Response(served: [url], recorded: ["\(url)&sdk_decision_latency_ms=42"])
        let noLatency = LatencyPairExpectations.Response(
            served: [url], recorded: ["\(url)&sdk_decision_request_id=\(idA)"]
        )
        let neither = LatencyPairExpectations.Response(served: [url], recorded: [url])
        for bad in [noId, noLatency, neither] {
            #expect(failures([bad]).count == 1)
        }
    }

    @Test func aRepeatedKeyFails() {
        let url = served("i", "a")
        let twice = pair(pair(url, "42", idA), "43", idA)
        #expect(!failures([.init(served: [url], recorded: [twice])]).isEmpty)
    }

    @Test(arguments: ["-1", "4.5", "", "abc", "007", "1e3", "+5"])
    func aLatencyThatIsNotADecimalIntegerFails(latency: String) {
        #expect(!failures([response("a", latency: latency, id: idA)]).isEmpty)
    }

    @Test(arguments: [
        "0B9F6A52-7C1E-4D3A-8F2B-1C5D9E7A3B60", "0b9f6a52-7c1e-1d3a-8f2b-1c5d9e7a3b60",
        "0b9f6a52-7c1e-4d3a-cf2b-1c5d9e7a3b60", "0b9f6a527c1e4d3a8f2b1c5d9e7a3b60", "x",
    ])
    func anIdThatIsNotALowercaseUUIDv4Fails(id: String) {
        #expect(!failures([response("a", id: id)]).isEmpty)
    }

    @Test func aTamperedTokenFails() {
        let url = served("i", "a")
        let tampered = pair(url.replacingOccurrences(of: "%2B", with: "%2b"), "42", idA)
        let messages = failures([.init(served: [url], recorded: [tampered])])
        #expect(messages.contains { $0.contains("none of the served URLs") })
    }

    @Test func aPairThatIsNotAtTheEndFails() {
        let url = served("i", "a")
        let trailing = "\(pair(url, "42", idA))&x=1"
        #expect(!failures([.init(served: [url], recorded: [trailing])]).isEmpty)
    }

    @Test func aMismatchedPairWithinAnAnswerFails() {
        let urls = [served("i", "a"), served("c", "a")]
        let mixed = LatencyPairExpectations.Response(
            served: urls, recorded: [pair(urls[0], "42", idA), pair(urls[1], "43", idA)]
        )
        let messages = failures([mixed])
        #expect(messages.count == 1)
        #expect(messages[0].contains("different pairs"))
        let otherId = LatencyPairExpectations.Response(
            served: urls, recorded: [pair(urls[0], "42", idA), pair(urls[1], "42", idB)]
        )
        #expect(!failures([otherId]).isEmpty)
    }

    @Test func theSameIdAcrossAnswersFails() {
        let messages = failures([response("a", id: idA), response("b", id: idA)])
        #expect(messages.count == 1)
        #expect(messages[0].contains("response 2 carries the id of response 1"))
    }

    @Test func anAnswerWithNoBeaconFails() {
        #expect(!failures([.init(served: [served("i", "a")], recorded: [])]).isEmpty)
    }

    @Test func aClaimLeftOutOfExpectIsNotChecked() {
        let same = [response("a", id: idA), response("b", id: idA)]
        #expect(LatencyPairExpectations.failures(responses: same, expect: ["everyBeaconCarriesPair": true]).isEmpty)
    }

    // MARK: the exact append

    private func exact(_ served: String, _ recorded: String) -> Bool {
        LatencyPairExpectations.isServedPlusPair(recorded, served)
    }

    private var pairText: String {
        "sdk_decision_latency_ms=42&sdk_decision_request_id=\(idA)"
    }

    @Test func aLostSegmentOrAnExtraSeparatorFailsTheExactAppend() {
        let doubled = "https://t/v1/tracking?e=T&&k=d"
        #expect(!exact(doubled, "https://t/v1/tracking?e=T&k=d&\(pairText)"))
        #expect(exact(doubled, "https://t/v1/tracking?e=T&&k=d&\(pairText)"))
        #expect(!failures([.init(served: [doubled], recorded: ["https://t/v1/tracking?e=T&k=d&\(pairText)"])]).isEmpty)
        let plain = "https://t/v1/tracking?e=abc"
        #expect(!exact(plain, "https://t/v1/tracking?e=abc&&\(pairText)"))
        #expect(exact(plain, "https://t/v1/tracking?e=abc&\(pairText)"))
    }

    @Test func aTrailingAmpersandFragmentAndNoQueryAreAppendedExactly() {
        #expect(exact("https://t/v1/tracking?e=abc&", "https://t/v1/tracking?e=abc&\(pairText)"))
        #expect(exact("https://t/v1/tracking?e=abc#sec", "https://t/v1/tracking?e=abc&\(pairText)#sec"))
        #expect(!exact("https://t/v1/tracking?e=abc#sec", "https://t/v1/tracking?e=abc#sec&\(pairText)"))
        #expect(exact("https://t/v1/tracking", "https://t/v1/tracking?\(pairText)"))
        let one = LatencyPairExpectations.Response(
            served: ["https://t/v1/tracking?e=abc#sec"], recorded: ["https://t/v1/tracking?e=abc&\(pairText)#sec"]
        )
        #expect(failures([one]).isEmpty)
    }

    @Test func aServedURLAlreadyHoldingATimingKeyGoesOutUnchanged() {
        let served = "https://t/v1/tracking?e=abc&sdk_decision_latency_ms=1"
        #expect(exact(served, served))
        #expect(!exact(served, "\(served)&\(pairText)"))
        #expect(LatencyPairExpectations.expectedSend(served, latency: "42", requestId: idA) == served)
    }

    // MARK: removing the keys

    @Test func removingTheKeysKeepsEveryOtherCharacter() {
        let url = "https://t.example/v1/tracking?e=ab%2Bc%3D+d=&k=i&z"
        #expect(LatencyPairExpectations.removingTimingKeys(from: pair(url, "42", idA)) == url)
        #expect(LatencyPairExpectations.removingTimingKeys(from: "\(url)&sdk_form_load_latency_ms=9") == url)
        #expect(LatencyPairExpectations.removingTimingKeys(from: url) == url)
        // By exact name only: a similar name, and a percent-encoded one, stay.
        let similar = "https://t.example/x?my_sdk_decision_latency_ms=1&sdk%5Fdecision%5Frequest%5Fid=2"
        #expect(LatencyPairExpectations.removingTimingKeys(from: similar) == similar)
        // Middle of the query, and a fragment.
        #expect(
            LatencyPairExpectations.removingTimingKeys(
                from: "https://t/x?a=1&sdk_decision_latency_ms=5&b=2#f"
            ) == "https://t/x?a=1&b=2#f"
        )
    }

    // MARK: the block's shape

    @Test func theLT1BlockHasTheExpectedShape() {
        let block: [String: Any] = [
            "responses": 2, "fire": ["impression", "click"], "expect": everything,
        ]
        #expect(LatencyPairExpectations.shapeFailures(block).isEmpty)
    }

    @Test func anUnknownKeyOrKindIsRefused() {
        var block: [String: Any] = ["responses": 2, "fire": ["impression"], "expect": everything]
        block["extra"] = 1
        #expect(LatencyPairExpectations.shapeFailures(block).count == 1)
        #expect(!LatencyPairExpectations.shapeFailures(["responses": 1, "fire": ["view"], "expect": everything])
            .isEmpty)
        var expect = everything
        expect["somethingNew"] = true
        #expect(!LatencyPairExpectations.shapeFailures(["responses": 1, "fire": ["click"], "expect": expect]).isEmpty)
        #expect(!LatencyPairExpectations.shapeFailures(["responses": 0, "fire": ["click"], "expect": everything])
            .isEmpty)
    }

    @Test func everyPresentExpectValueMustBeABoolean() {
        func shape(_ expect: [String: Any]) -> [String] {
            LatencyPairExpectations.shapeFailures(["responses": 1, "fire": ["click"], "expect": expect])
        }
        #expect(!shape(["everyBeaconCarriesPair": "true"]).isEmpty)
        #expect(!shape(["everyBeaconCarriesPair": 1]).isEmpty)
        #expect(!shape(["everyBeaconCarriesPair": NSNull()]).isEmpty)
        #expect(shape(["everyBeaconCarriesPair": false]).isEmpty)
        #expect(shape(["everyBeaconCarriesPair": true, "samePairWithinResponse": false]).isEmpty)
        #expect(shape([:]).isEmpty)
    }

    @Test func theVendoredManifestCarriesLT1() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tools/JourneyE2E/scenarios.json")
        let root = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let scenarios = try #require(root["scenarios"] as? [[String: Any]])
        let blocks = scenarios.compactMap { $0["latencyPair"] as? [String: Any] }
        #expect(!blocks.isEmpty)
        for block in blocks {
            #expect(LatencyPairExpectations.shapeFailures(block).isEmpty)
        }
    }
}
