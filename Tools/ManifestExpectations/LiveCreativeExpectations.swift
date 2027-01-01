import AdMoai
import Foundation

// The `expect.creative` keys of the shared scenario manifest (@admoai/sdk-scenarios), as one
// pure function over a decoded creative. Lives in its own library target so the live runner
// (`journey-e2e`, an executable) and `swift test` execute the very same code: the runner proves it
// against a real engine, the unit tests prove its pass and fail paths offline.
//
// schemaVersion 4 added five keys (ST1-ST12) with exactly the semantics of the fixture-scenario
// keys of the same name (FixtureScenariosTests): `metadata`, `templateKey`, `contentKeys`,
// `styleIn`, `journeyStageKey`. schemaVersion 5 added `slides` and `clickKeys` (same semantics as
// the fixture keys; FixtureScenariosTests calls `slideFailures` below, so there is one
// implementation) and the live `slideTracking` block: `beaconLabels` maps what the SDK
// dispatched back to {slide, view|click key} and `acceptanceFailures` is the "engine accepts
// every beacon" check shared with `pinTracking`. A key this file does not know is a failure,
// never ignored: a runner that skipped a key would report green for a claim it never checked.
// schemaVersion 11 made `prefillAttributeKeys` optional inside `interactiveExperience` (absent:
// the descriptor carries none; a `preference_collector` claim also asserts `formExperience` is a
// survey) and schemaVersion 12 added the `slideChange` step of `slideTracking`.

public enum LiveCreativeExpectations {
    /// The five keys schemaVersion 4 added plus the two schemaVersion 5 added.
    public static let standardFormatKeys: Set<String> = [
        "metadata", "templateKey", "contentKeys", "styleIn", "journeyStageKey", "slides", "clickKeys",
    ]

    /// Keys of a live scenario's `slideTracking` block, of its steps, and of its `expect`.
    public static let slideTrackingKeys: Set<String> = ["steps", "expect"]
    public static let slideStepKeys: Set<String> = ["slideView", "slideClick", "fireClick", "slideChange"]
    public static let slideTrackingExpectKeys: Set<String> = ["beacons", "engineAcceptsEveryBeacon"]
    /// Keys of one element of `expect.creative.slides`.
    public static let slideKeys: Set<String> = ["slideId", "position", "contentKeys", "viewKeys", "clickKeys"]

    /// Every key under `expect.creative` the live runner understands: the ones it has always
    /// had (the fields of the runner's `ManifestCreative`) plus the five above.
    public static let knownKeys: Set<String> = standardFormatKeys.union([
        "requireMetadata", "requireAdvertiser", "requireTemplate", "requireContents", "journey",
        "formatEquals", "deliveryEquals", "priorityIn", "impressions", "clicksAtLeast",
        "matchedPointsAtLeast", "matchedPointsEquals", "matchedPointsNone",
        "matchedPointsNearestFirst", "matchedPointsWellFormed", "matchedPointsHaveBeacons",
        "matchedPointsHaveClickUrl", "videoEventCount", "videoEventKeys", "requireVastTagUrl",
        "requireVastXmlDecodes", "metadataIsSkippable", "skipOffsetSecondsEquals",
        "helperIsSkippable", "helperSkipOffsetEquals", "endCardModeEquals", "interactiveExperience",
    ])

    /// Keys of a `slideChange` step (schemaVersion 12): `{"slide": 2, "change": "user"}`.
    public static let slideChangeKeys: Set<String> = ["slide", "change"]

    /// Keys of an `expect.creative.interactiveExperience` object (schemaVersion 8).
    public static let interactiveExperienceKeys: Set<String> = ["type", "prefillAttributeKeys"]

    /// The keys a `metadata` expectation may name.
    public static let metadataKeys = [
        "effectiveStandardFormatKey", "effectiveStandardFormatVersion", "templateSource", "assetContext",
        "language",
    ]

    /// Keys of `expect` this runner does not know. Non-empty means the scenario cannot be judged.
    public static func unknownKeys(in expect: [String: Any]) -> [String] {
        expect.keys.filter { !knownKeys.contains($0) }.sorted()
    }

    /// Checks the schemaVersion 4 and 5 keys present in `expect` against the served creative and
    /// returns one message per failed claim (empty = all hold).
    public static func failures(expect: [String: Any], creative: Creative) -> [String] {
        var out: [String] = []
        if let value = expect["metadata"] {
            out += metadataFailures(value, creative.metadata)
        }
        if let value = expect["templateKey"] {
            let actual = creative.template?.key
            if actual != value as? String || !(value is String) {
                out.append("templateKey is \(describe(value)) (got \(describe(actual)))")
            }
        }
        if let value = expect["contentKeys"] {
            guard let wanted = value as? [String] else {
                out.append("contentKeys is a list of strings (got \(value))")
                return out
            }
            // Slides and matched points are asserted through their own fields, so they are not
            // plain contents (same exclusion as the fixture interpreter).
            let plain = Set(creative.contents.map(\.key)).subtracting(["slides", "matched_points"])
            if plain != Set(wanted) {
                out.append("contentKeys is exactly \(wanted.sorted()) (got \(plain.sorted()))")
            }
        }
        if let value = expect["styleIn"] {
            guard let allowed = value as? [String], !allowed.isEmpty else {
                out.append("styleIn is a non-empty list of strings (got \(value))")
                return out
            }
            let style = creative.template?.style
            if !allowed.contains(style ?? "\u{0}") {
                out.append("template.style is one of \(allowed) (got \(describe(style)))")
            }
        }
        if let value = expect["journeyStageKey"] {
            if expect["journey"] as? Bool != true {
                out.append("journeyStageKey needs \"journey\": true beside it")
            }
            let actual = creative.journey?.stageKey
            if actual != value as? String || !(value is String) {
                out.append("journey.stageKey is \(describe(value)) (got \(describe(actual)))")
            }
        }
        if let value = expect["clickKeys"] {
            guard let wanted = value as? [String] else {
                out.append("clickKeys is a list of strings (got \(value))")
                return out
            }
            let actual = Set((creative.tracking.clicks ?? []).map(\.key))
            if actual != Set(wanted) {
                out.append("clickKeys is exactly \(wanted.sorted()) (got \(actual.sorted()))")
            }
        }
        if let value = expect["slides"] {
            guard let wanted = value as? [[String: Any]] else {
                out.append("slides is a list of objects (got \(value))")
                return out
            }
            out += slideFailures(wanted, creative.slides)
        }
        return out
    }

    /// `expect.slides`: the ordered, exact list of served slides. Each element's three key lists
    /// are exact sets. One message per failed claim; this is the one implementation (the fixture
    /// scenarios call it too).
    public static func slideFailures(_ expected: [[String: Any]], _ slides: [Slide]) -> [String] {
        var out: [String] = []
        if slides.count != expected.count {
            out.append("slide count is \(expected.count) (got \(slides.count))")
        }
        for (index, want) in expected.enumerated() where index < slides.count {
            let slide = slides[index]
            let label = "slide \(index + 1)"
            for key in want.keys.sorted() where !slideKeys.contains(key) {
                out.append("\(label): unknown slide expect key \(key)")
            }
            if slide.slideId != want["slideId"] as? String {
                out.append("\(label) slideId is \(describe(want["slideId"])) (got \(slide.slideId))")
            }
            if slide.position != want["position"] as? Int {
                out.append("\(label) position is \(describe(want["position"])) (got \(slide.position))")
            }
            let sets: [(String, Set<String>)] = [
                ("contentKeys", Set(slide.contents.map(\.key))),
                ("viewKeys", Set((slide.tracking?.views ?? []).map(\.key))),
                ("clickKeys", Set((slide.tracking?.clicks ?? []).map(\.key))),
            ]
            for (name, actual) in sets where actual != Set(want[name] as? [String] ?? []) {
                out
                    .append(
                        "\(label) \(name) is exactly \((want[name] as? [String] ?? []).sorted()) (got \(actual.sorted()))"
                    )
            }
        }
        return out
    }

    // MARK: interactiveExperience (live, schemaVersion 8)

    /// `expect.creative.interactiveExperience`: `false` (the creative carries no descriptor) or
    /// `{ type, prefillAttributeKeys }` (it carries that descriptor, well formed). From
    /// schemaVersion 11 `prefillAttributeKeys` may be left out: `{ type }` alone asserts the type
    /// and that the descriptor carries no prefill attribute keys; for `preference_collector` it holds
    /// the survey's `formExperience` to the same well-formedness. `launchURL` is
    /// the form's launch URL read through the SDK's testing seam (it is internal), and
    /// `receivedAt` is when the response arrived, which `expiresAt` must be after.
    ///
    /// The non-empty `preparationToken` and the https `launchUrl` are not re-checked here: the SDK
    /// decodes `.leadGeneration` only when both hold, anything else is `.unsupported`. What is left
    /// to assert is what the decoder does not: the id prefixes, a launch URL without query or
    /// fragment, and the expiry relative to the response.
    public static func interactiveExperienceFailures(
        _ expected: Any, creative: Creative, launchURL: URL?, receivedAt: Date
    ) -> [String] {
        if let none = expected as? Bool, !none {
            guard let actual = creative.interactiveExperience else { return [] }
            return ["interactiveExperience is absent (got \(actual))"]
        }
        guard let wanted = expected as? [String: Any] else {
            return ["interactiveExperience is false or an object (got \(expected))"]
        }
        var out: [String] = []
        for key in wanted.keys.sorted() where !interactiveExperienceKeys.contains(key) {
            out.append("interactiveExperience names unknown key \(key) (known: \(interactiveExperienceKeys.sorted()))")
        }
        guard let type = wanted["type"] as? String else {
            return out + ["interactiveExperience.type is a string (got \(describe(wanted["type"])))"]
        }
        let listed = wanted["prefillAttributeKeys"]
        if listed != nil, !(listed is [String]) {
            return out +
                [
                    "interactiveExperience.prefillAttributeKeys is a list of strings when present (got \(describe(listed)))",
                ]
        }
        // Absent means "none": a `{ type }` expectation is a claim that no key is prefilled.
        let keys = listed as? [String] ?? []
        guard let actual = creative.interactiveExperience else {
            return out + ["the creative carries an interactiveExperience of type \(type) (got absent)"]
        }
        guard type == "lead_generation" else {
            // Only a Lead Generation form asks the app for values: no other type carries prefill keys.
            if !keys.isEmpty {
                out.append("interactiveExperience.prefillAttributeKeys is empty for type \(type) (claimed \(keys))")
            }
            // A survey reads as `.unsupported` through `interactiveExperience` (unchanged since
            // 1.12.0) and as its own form through `formExperience`, which this SDK can open; the
            // v11 shape holds that form to every v8 assertion but the prefill list.
            if type == FormExperienceType.preferenceCollector.rawValue {
                if let form = creative.formExperience, form.type == .preferenceCollector {
                    out += descriptorFailures(
                        ids: (form.formId, form.preparedVersionId, form.formInstanceId),
                        expiresAt: form.expiresAt, launchURL: launchURL, receivedAt: receivedAt
                    )
                } else {
                    out
                        .append(
                            "formExperience is a \(type) form (got \(describe(creative.formExperience?.type.rawValue)))"
                        )
                }
            }
            if case let .unsupported(actualType) = actual, actualType == type {
                return out
            }
            return out + ["interactiveExperience is unsupported with type \(type) (got \(actual))"]
        }
        guard case let .leadGeneration(experience) = actual else {
            return out + ["interactiveExperience is a lead_generation descriptor (got \(actual))"]
        }
        let gotKeys = experience.prefillAttributeKeys.map(\.rawValue)
        if gotKeys != keys {
            out.append("interactiveExperience.prefillAttributeKeys is \(keys), in that order (got \(gotKeys))")
        }
        return out + descriptorFailures(
            ids: (experience.formId, experience.preparedVersionId, experience.formInstanceId),
            expiresAt: experience.expiresAt, launchURL: launchURL, receivedAt: receivedAt
        )
    }

    /// What the decoder does not hold for any form type: the id prefixes, a clean https launch URL,
    /// and an expiry after the response arrived.
    private static func descriptorFailures(
        ids: (formId: String, preparedVersionId: String, formInstanceId: String),
        expiresAt: Date, launchURL: URL?, receivedAt: Date
    ) -> [String] {
        var out: [String] = []
        for (name, value, prefix) in [
            ("formId", ids.formId, "form_"),
            ("preparedVersionId", ids.preparedVersionId, "form_version_"),
            ("formInstanceId", ids.formInstanceId, "form_instance_"),
        ] where !value.hasPrefix(prefix) {
            out.append("interactiveExperience.\(name) starts with \(prefix) (got \(value))")
        }
        out += launchURLFailures(launchURL)
        if expiresAt <= receivedAt {
            out
                .append(
                    "interactiveExperience.expiresAt is after the response was received (got \(expiresAt), received \(receivedAt))"
                )
        }
        return out
    }

    private static func launchURLFailures(_ url: URL?) -> [String] {
        guard let url else { return ["interactiveExperience.launchUrl is readable (got absent)"] }
        var out: [String] = []
        if url.scheme?.lowercased() != "https" {
            out.append("interactiveExperience.launchUrl is https (got \(url.absoluteString))")
        }
        if (url.host ?? "").isEmpty {
            out.append("interactiveExperience.launchUrl has a host (got \(url.absoluteString))")
        }
        if url.query != nil {
            out.append("interactiveExperience.launchUrl has no query (got \(url.absoluteString))")
        }
        if url.fragment != nil {
            out.append("interactiveExperience.launchUrl has no fragment (got \(url.absoluteString))")
        }
        return out
    }

    // MARK: slideTracking (live, schemaVersion 5)

    /// Names a dispatched tracking URL by what it is on `creative`: `slide 2 view slide_view` or
    /// `slide 2 click default`, or `unknown <url>` for a URL that is none of the slides' trackers.
    public static func beaconLabel(url: String, creative: Creative) -> String {
        for (index, slide) in creative.slides.enumerated() {
            if let item = slide.tracking?.views?
                .first(where: { LatencyPairExpectations.removingTimingKeys(from: $0.url) == url })
            {
                return "slide \(index + 1) view \(item.key)"
            }
            if let item = slide.tracking?.clicks?
                .first(where: { LatencyPairExpectations.removingTimingKeys(from: $0.url) == url })
            {
                return "slide \(index + 1) click \(item.key)"
            }
        }
        return "unknown \(url)"
    }

    /// The label of one expected beacon (`{slide, view}` / `{slide, click}`), or nil when it is
    /// not of that shape.
    public static func beaconLabel(expected beacon: [String: Any]) -> String? {
        guard let slide = beacon["slide"] as? Int else { return nil }
        if let key = beacon["view"] as? String {
            return "slide \(slide) view \(key)"
        }
        if let key = beacon["click"] as? String {
            return "slide \(slide) click \(key)"
        }
        return nil
    }

    /// A parsed `slideChange` step (schemaVersion 12).
    public enum SlideChangeStep: Equatable {
        case change(slide: Int, change: SlideChange)
        case malformed(String)
    }

    /// Reads a `slideChange` step: `{"slide": <1-based Int>, "change": "user" | "automatic"}`.
    /// Anything else (another `change`, a missing or non-int `slide`, an extra key, a value that
    /// is not an object) is `.malformed` with the reason: a refusal to judge, never a guess.
    public static func parseSlideChange(_ value: Any?) -> SlideChangeStep {
        guard let object = value as? [String: Any] else {
            return .malformed("slideChange is an object {slide, change} (got \(describe(value)))")
        }
        if let key = object.keys.sorted().first(where: { !slideChangeKeys.contains($0) }) {
            return .malformed("slideChange names unknown key \(key) (known: \(slideChangeKeys.sorted()))")
        }
        // `is Bool` holds for a JSON 1 read by `JSONSerialization`: the type code tells them apart.
        guard let slide = object["slide"] as? Int, !LatencyPairExpectations.isBoolean(object["slide"]),
              slide >= 1
        else {
            return .malformed("slideChange.slide is a 1-based integer (got \(describe(object["slide"])))")
        }
        switch object["change"] as? String {
        case "user": return .change(slide: slide, change: .user)
        case "automatic": return .change(slide: slide, change: .automatic)
        default:
            return .malformed("slideChange.change is \"user\" or \"automatic\" (got \(describe(object["change"])))")
        }
    }

    /// The `view` key a `slideChange` of `change` sends: `slide_swipe` (user) or `slide_auto_swipe`.
    public static func swipeKey(for change: SlideChange) -> String {
        change == .user ? "slide_swipe" : "slide_auto_swipe"
    }

    /// `slideTracking.expect.beacons`: the exact list of first-party beacons the SDK dispatched,
    /// `dispatchedSteps` holding the tracking URLs observed during each of `steps`, in step order.
    ///
    /// The manifest lists the beacons as one ordered list, so each one is first tied to the step
    /// that can produce it, walking both in order: a `slideView` step owns at most one view of its
    /// slide, a `slideClick` step at most one view of its slide followed by at most one click of
    /// it, a `slideChange` step (schemaVersion 12) at most the view of its slide followed by at most
    /// one swipe view of it (`slide_swipe` for a user move, `slide_auto_swipe` for an automatic one),
    /// and a `fireClick` step no first-party slide beacon. A beacon no step can own fails the
    /// list. Each step's beacons are then compared as a multiset: the live runner sees requests as
    /// the transport starts loading them, which reflects transport order, not the order the SDK
    /// dispatched them in. The SDK's own dispatch order (view before click) is pinned offline by
    /// fixture F18 through the dispatch seam.
    public static func beaconFailures(
        expected: [[String: Any]], steps: [[String: Any]], dispatchedSteps: [[String]], creative: Creative
    ) -> [String] {
        var wanted: [(slide: Int, label: String, isView: Bool)] = []
        for beacon in expected {
            guard let label = beaconLabel(expected: beacon), let slide = beacon["slide"] as? Int else {
                return ["beacon \(beacon) is {slide, view} or {slide, click}"]
            }
            wanted.append((slide, label, beacon["view"] != nil))
        }
        guard dispatchedSteps.count == steps.count else {
            return ["beacons were observed for \(dispatchedSteps.count) step(s), the block has \(steps.count)"]
        }
        var perStep: [[String]] = []
        var next = 0
        for step in steps {
            var owned: [String] = []
            func take(slide: Int, view: Bool, label: String? = nil) {
                if next < wanted.count, wanted[next].slide == slide, wanted[next].isView == view,
                   label == nil || wanted[next].label == label
                {
                    owned.append(wanted[next].label)
                    next += 1
                }
            }
            if let n = step["slideView"] as? Int {
                take(slide: n, view: true)
            } else if let n = step["slideClick"] as? Int {
                take(slide: n, view: true)
                take(slide: n, view: false)
            } else if case let .change(n, change) = parseSlideChange(step["slideChange"]) {
                take(slide: n, view: true, label: "slide \(n) view slide_view")
                take(slide: n, view: true, label: "slide \(n) view \(swipeKey(for: change))")
            }
            perStep.append(owned)
        }
        if next < wanted.count {
            return ["beacons \(wanted[next...].map(\.label)) belong to no step of \(steps)"]
        }
        let actualSteps = dispatchedSteps.map { $0.map { beaconLabel(url: $0, creative: creative) } }
        var out: [String] = []
        for (index, (want, got)) in zip(perStep, actualSteps).enumerated() where want.sorted() != got.sorted() {
            out.append("step \(index + 1) \(steps[index]) sends \(want) (got \(got)), compared as a set")
        }
        return out
    }

    /// `engineAcceptsEveryBeacon`: every beacon sent got an answer, and none below 200 or at 400
    /// and above (a click's 3xx is the engine recording it). The definition `pinTracking` uses.
    public static func acceptanceFailures(
        sentCount: Int, answered: [(url: String, status: Int)]
    ) -> [String] {
        var out: [String] = []
        if answered.count != sentCount {
            out.append("the engine answered every beacon (\(answered.count)/\(sentCount))")
        }
        let rejected = answered.filter { !(200 ..< 400).contains($0.status) }
        if !rejected.isEmpty {
            out.append("the engine accepts every beacon (rejected: \(rejected.map(\.status)))")
        }
        return out
    }

    /// Structural check of a live `slideTracking` block; every message is a refusal to judge.
    public static func slideTrackingShapeFailures(_ block: [String: Any], creativeExpect: [String: Any]) -> [String] {
        var out: [String] = []
        for key in block.keys.sorted() where !slideTrackingKeys.contains(key) {
            out.append("slideTracking names unknown key \(key)")
        }
        let inner = block["expect"] as? [String: Any] ?? [:]
        for key in inner.keys.sorted() where !slideTrackingExpectKeys.contains(key) {
            out.append("slideTracking.expect names unknown key \(key)")
        }
        for step in block["steps"] as? [[String: Any]] ?? [] {
            for key in step.keys.sorted() where !slideStepKeys.contains(key) {
                out.append("slideTracking step names unknown key \(key)")
            }
            if step.keys.contains("slideChange"), case let .malformed(reason) = parseSlideChange(step["slideChange"]) {
                out.append("slideTracking step: \(reason)")
            }
        }
        if creativeExpect["slides"] == nil {
            out.append("slideTracking needs expect.creative.slides")
        }
        return out
    }

    private static func metadataFailures(_ value: Any, _ metadata: Metadata?) -> [String] {
        guard let wanted = value as? [String: Any] else {
            return ["metadata is an object (got \(value))"]
        }
        var out: [String] = []
        for (key, expected) in wanted.sorted(by: { $0.key < $1.key }) {
            let actual: Any?
            switch key {
            case "effectiveStandardFormatKey": actual = metadata?.effectiveStandardFormatKey
            case "effectiveStandardFormatVersion": actual = metadata?.effectiveStandardFormatVersion
            case "templateSource": actual = metadata?.templateSource
            case "assetContext": actual = metadata?.assetContext
            case "language": actual = metadata?.language
            default:
                out.append("metadata expectation names unknown key \(key) (known: \(metadataKeys))")
                continue
            }
            if expected is NSNull {
                if actual != nil {
                    out.append("metadata.\(key) is absent (got \(describe(actual)))")
                }
            } else if !equal(expected, actual) {
                out.append("metadata.\(key) is \(describe(expected)) (got \(describe(actual)))")
            }
        }
        return out
    }

    private static func equal(_ expected: Any, _ actual: Any?) -> Bool {
        switch (expected, actual) {
        case let (e as String, a as String): e == a
        case let (e as Int, a as Int): e == a
        default: false
        }
    }

    private static func describe(_ value: Any?) -> String {
        guard let value, !(value is NSNull) else { return "absent" }
        return "\(value)"
    }
}
