import Foundation

public typealias DecisionResponse = [Decision]

public struct Decision: Decodable {
    public let placement: String
    public let creatives: [Creative]?
}

public extension Decision {
    /// `true` when this decision carries at least one creative to render.
    var hasCreative: Bool {
        creatives?.isEmpty == false
    }

    /// `true` for a no-ad response.
    ///
    /// Treats `creatives: []` (single-brand takeover protection) and `creatives: null` /
    /// absent (ordinary no-fill) **uniformly** — the difference is incidental (the reason
    /// lives only in server logs). The SDK deliberately exposes no "protected no-ad" signal
    /// and performs no local ad substitution: a no-ad response yields nothing to render and
    /// nothing to track.
    var isNoAd: Bool {
        !hasCreative
    }
}

public struct Creative: Decodable {
    public let contents: [Content]
    public let metadata: Metadata?
    public let advertiser: Advertiser
    public let template: Template?
    public let tracking: Tracking
    public let verificationScriptResources: [VerificationScriptResource]?
    public let delivery: String? // "vast_tag", "vast_xml", "json" - optional for native ads
    public let vast: VastData?
    /// Journey Takeover Ads: read-only Journey metadata, present only for Journey serves.
    /// `nil` for normal ads (backward compatible).
    public let journey: CreativeJourney?
    /// The Advertiser Locations this creative is promoting, nearest first (Sponsored Pin
    /// Locations, epic #3138). Empty for every creative that is not a Sponsored Pin creative.
    ///
    /// Resolved once at decode from the `matched_points` entry in ``contents``, where the wire
    /// format puts it — mirroring it here as well would give two places to read the same thing
    /// and one of them to forget.
    ///
    /// **Rendering these is your job.** The SDK draws no map and knows nothing about
    /// clustering, sheets or scroll position, which is exactly why it never fires a point
    /// event on your behalf. See ``AdMoai/trackPointView(_:)``.
    public let matchedPoints: [MatchedPoint]
    /// A Carousel's slides, in the order the server sent them (never re-sorted by
    /// ``Slide/position``). Empty for every creative that is not a Carousel.
    ///
    /// Each slide carries its own contents and its own trackers, and they stay attached to the
    /// slide: a slide view or click is reported with that slide's ``SlideTracking``, not with the
    /// creative's. The creative-level ``tracking`` of a Carousel has no click.
    ///
    /// **Rendering the slides is your job.** The SDK draws no carousel and knows nothing about
    /// paging, scroll position or which slide is on screen.
    public let slides: [Slide]
    /// The interactive experience this creative opens when tapped, when it has one (Lead
    /// Generation forms). `nil` for every creative without one. Decoding never fails the
    /// creative: a descriptor the SDK cannot use is ``InteractiveExperience/unsupported(type:)``,
    /// and the app must not show that creative, because there is nothing for a tap to open.
    ///
    /// Opening it is the app's job, and it only happens after the app opted in with
    /// ``AdMoai/enableInteractiveExperiences(valueProvider:)``.
    public let interactiveExperience: InteractiveExperience?
    /// The form this creative opens when tapped, of any type this SDK can open: a Lead Generation
    /// form or a survey.
    /// `nil` when the creative carries no form, or one that is malformed or of a type this SDK does
    /// not know; decoding never fails the creative. Present whether or not the app declared the
    /// type: the app is sent a survey only after ``AdMoai/enablePreferenceCollector()``.
    public let formExperience: FormExperience?
}

extension Creative {
    private enum CodingKeys: String, CodingKey {
        case contents, metadata, advertiser, template, tracking
        case verificationScriptResources, delivery, vast, journey, interactiveExperience
    }

    /// Tolerant Reader decoder (Journey scope, PR A): a present-but-malformed `journey`,
    /// `tracking`, or `contents` never throws. `contents` drops malformed entries;
    /// `advertiser`/`tracking` fall back to empty; optional fields degrade to `nil`.
    /// PR B extends total tolerance to the surrounding envelope and sibling types.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.contents =
            ((try? c.decode([SafelyDecodable<Content>].self, forKey: .contents)) ?? [])
                .compactMap(\.value)
        self.metadata = try? c.decode(Metadata.self, forKey: .metadata)
        self.advertiser = (try? c.decode(Advertiser.self, forKey: .advertiser)) ?? Advertiser()
        self.template = try? c.decode(Template.self, forKey: .template)
        self.tracking = (try? c.decode(Tracking.self, forKey: .tracking)) ?? Tracking()
        self.verificationScriptResources =
            (try? c.decode([SafelyDecodable<VerificationScriptResource>].self,
                           forKey: .verificationScriptResources))?
            .compactMap(\.value)
        self.delivery = try? c.decode(String.self, forKey: .delivery)
        self.vast = try? c.decode(VastData.self, forKey: .vast)
        self.journey = try? c.decode(CreativeJourney.self, forKey: .journey)
        self.interactiveExperience = InteractiveExperience.read(
            from: c,
            forKey: CodingKeys.interactiveExperience,
            anchor: decoder.userInfo[ServerTimeAnchor.userInfoKey] as? ServerTimeAnchor,
            timing: DecisionTimingTag(from: decoder).timing
        )
        self.formExperience = FormExperience.read(
            from: c,
            forKey: CodingKeys.interactiveExperience,
            anchor: decoder.userInfo[ServerTimeAnchor.userInfoKey] as? ServerTimeAnchor,
            timing: DecisionTimingTag(from: decoder).timing
        )
        // Decoded straight off the wire rather than through `contents`' `AnyCodable` values,
        // so the points arrive typed without a re-encode round trip. Tolerant at both levels:
        // a malformed entry is dropped and a malformed point inside a good entry is dropped,
        // and neither can fail the creative.
        self.matchedPoints =
            ((try? c.decode([SafelyDecodable<MatchedPointsEntry>].self, forKey: .contents)) ?? [])
                .compactMap(\.value)
                .first { $0.key == MatchedPointsEntry.contentKey }
                .map { $0.value.compactMap(\.value) } ?? []
        // Same approach as `matchedPoints`: straight off the wire, server order kept (never
        // sorted by `position`). A slide that lacks a usable id or position is dropped on its own,
        // and a malformed entry inside a slide is dropped on its own; neither can fail the
        // creative. The `slides` entry also stays in `contents`, exactly as before.
        self.slides =
            ((try? c.decode([SafelyDecodable<SlidesEntry>].self, forKey: .contents)) ?? [])
                .compactMap(\.value)
                .first { $0.key == SlidesEntry.contentKey }
                .map { $0.value.compactMap(\.value) } ?? []
    }
}

/// The `contents` entry that carries a Carousel's slides, decoded as itself rather than as an
/// `AnyCodable` blob. Only the entry whose key matches is kept.
struct SlidesEntry: Decodable {
    static let contentKey = "slides"

    let key: String
    let value: [SafelyDecodable<Slide>]
}

/// The `contents` entry that carries Matched Points, decoded as itself rather than as an
/// `AnyCodable` blob. Only the entry whose key matches is kept, so a creative's other content
/// entries decode through `Content` exactly as before.
struct MatchedPointsEntry: Decodable {
    static let contentKey = "matched_points"

    let key: String
    let value: [SafelyDecodable<MatchedPoint>]
}

/// One Advertiser Location a Sponsored Pin creative is promoting.
///
/// Read ``clickUrl`` verbatim. The engine has already applied the precedence — the location's
/// own URL, unless the campaign overrides every pin with the creative's default — so falling
/// back to the creative's URL would silently defeat a campaign that deliberately points each
/// shop at its own page.
public struct MatchedPoint: Decodable, Equatable {
    /// The Advertiser Location's public id. The server's internal integer never leaves it.
    public let id: String
    public let name: String
    /// Absent when the location has no address — never an empty string.
    public let address: String?
    public let latitude: Double
    public let longitude: Double
    /// Metres from the point the request searched around.
    public let distance: Int
    /// Where a click on this pin goes, already resolved. Absent when nothing supplies one: a
    /// pin with no destination is still a pin on the map.
    public let clickUrl: String?
    /// This point's own beacons. Absent leaves the point perfectly renderable — it simply has
    /// nothing to report.
    public let tracking: MatchedPointTracking?
}

/// One Matched Point's three beacon lists.
///
/// `views` and `taps` are analytics only and cost nothing. `clicks` is a standard billable
/// click at the campaign's CPC, attributed to that location — which is why
/// ``AdMoai/trackPointClick(_:)`` replaces the creative-level click rather than joining it.
public struct MatchedPointTracking: Decodable, Equatable {
    public let views: [TrackingItem]?
    public let taps: [TrackingItem]?
    public let clicks: [TrackingItem]?
    /// The pair of the answer these beacons came from. Not part of equality.
    var timingTag = DecisionTimingTag(nil)

    private enum CodingKeys: String, CodingKey { case views, taps, clicks }

    /// Same reading as the synthesized decoder, plus the answer's pair from the decoder.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.views = try c.decodeIfPresent([TrackingItem].self, forKey: .views)
        self.taps = try c.decodeIfPresent([TrackingItem].self, forKey: .taps)
        self.clicks = try c.decodeIfPresent([TrackingItem].self, forKey: .clicks)
        self.timingTag = DecisionTimingTag(from: decoder)
    }
}

/// One slide of a Carousel creative. See ``Creative/slides``.
///
/// Not `Equatable`: ``Content`` wraps an untyped ``AnyCodable`` value, and giving the public
/// `Content` an equality it does not have today would be an API change of its own.
public struct Slide: Decodable {
    /// The slide's public id (`slide_<ULID>`), stable across requests.
    public let slideId: String
    /// The slide's 1-based position as the server numbered it. Informational: the order of
    /// ``Creative/slides`` is the order to render.
    public let position: Int
    public let contents: [Content]
    /// This slide's own beacons. Absent leaves the slide perfectly renderable.
    public let tracking: SlideTracking?
}

/// One slide's beacon lists: the slide view and the slide click.
public struct SlideTracking: Decodable, Equatable {
    public let views: [TrackingItem]?
    public let clicks: [TrackingItem]?
    /// The pair of the answer these beacons came from. Not part of equality.
    var timingTag = DecisionTimingTag(nil)
}

extension Slide {
    private enum TolerantKeys: String, CodingKey { case slideId, position, contents, tracking }

    /// `slideId` and `position` are structurally required: a slide without them cannot be told
    /// apart or ordered by a publisher, so it throws here and the array level drops it
    /// (`SafelyDecodable`). Everything inside a slide is tolerant: contents drop malformed
    /// entries, a malformed `tracking` becomes `nil`.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: TolerantKeys.self)
        self.slideId = try c.decode(String.self, forKey: .slideId)
        self.position = try c.decode(Int.self, forKey: .position)
        self.contents =
            ((try? c.decode([SafelyDecodable<Content>].self, forKey: .contents)) ?? [])
                .compactMap(\.value)
        self.tracking = try? c.decode(SlideTracking.self, forKey: .tracking)
    }
}

extension SlideTracking {
    private enum TolerantKeys: String, CodingKey { case views, clicks }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: TolerantKeys.self)
        func list(_ key: TolerantKeys) -> [TrackingItem]? {
            (try? c.decode([SafelyDecodable<TrackingItem>].self, forKey: key))?.compactMap(\.value)
        }
        self.views = list(.views)
        self.clicks = list(.clicks)
        self.timingTag = DecisionTimingTag(from: decoder)
    }
}

/// Tolerant array-element wrapper: a malformed or non-object element decodes to `nil`
/// (dropped via `compactMap`) instead of failing the entire array decode. Swift fails a
/// whole `[T]` decode if any single element throws — this isolates that failure per-element.
struct SafelyDecodable<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

/// Read-only Journey Takeover Ads metadata (engine-owned). All fields are optional and
/// decoded tolerantly (unknown/absent/mistyped → `nil`); the SDK never infers or mutates them.
public struct CreativeJourney {
    public let dealId: String?
    public let instanceId: String?
    public let definitionKey: String?
    public let stageId: String?
    public let stageKey: String?
    public let stageNodeId: String?
    public let sessionId: String?
    /// Opt state; unknown wire values decode to `nil` (open-set).
    public let optStatus: JourneyOpt?
    public let isCompletion: Bool?
    /// Open-set string (e.g. cpm/cpc/cpv/cpcv/fixed/cpt/standard) — kept as `String?` so a
    /// future engine pricing model never breaks decoding.
    public let pricingModel: String?
    /// Open-set string (e.g. bill_per_stage/no_charge).
    public let fallbackBillingMode: String?
}

extension CreativeJourney: Decodable {
    private enum CodingKeys: String, CodingKey {
        case dealId, instanceId, definitionKey, stageId, stageKey, stageNodeId
        case sessionId, optStatus, isCompletion, pricingModel, fallbackBillingMode
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.dealId = try? c.decode(String.self, forKey: .dealId)
        self.instanceId = try? c.decode(String.self, forKey: .instanceId)
        self.definitionKey = try? c.decode(String.self, forKey: .definitionKey)
        self.stageId = try? c.decode(String.self, forKey: .stageId)
        self.stageKey = try? c.decode(String.self, forKey: .stageKey)
        self.stageNodeId = try? c.decode(String.self, forKey: .stageNodeId)
        self.sessionId = try? c.decode(String.self, forKey: .sessionId)
        self.optStatus = try? c.decode(JourneyOpt.self, forKey: .optStatus)
        self.isCompletion = try? c.decode(Bool.self, forKey: .isCompletion)
        self.pricingModel = try? c.decode(String.self, forKey: .pricingModel)
        self.fallbackBillingMode = try? c.decode(String.self, forKey: .fallbackBillingMode)
    }
}

public struct Content: Decodable {
    public let key: String
    /// The content value. May wrap `NSNull()` when the server sends a null value or omits the
    /// field (tolerant decoding), so read it with a conditional cast (`value.value as? String`)
    /// rather than a force cast (`as!`), which would crash on a null/absent value.
    public let value: AnyCodable
    public let type: String
}

public extension [Content] {
    func getContent(key: String) -> Content? {
        first { $0.key == key }
    }

    func hasContents() -> Bool {
        !isEmpty
    }

    func isType(key: String, type: String) -> Bool {
        contains { $0.key == key && $0.type == type }
    }
}

/// Strongly-typed ad priority.
///
/// Use `.rawValue` to get the underlying string if needed.
public enum Priority: String, Decodable {
    case house = "house"
    case sponsorship = "sponsorship"
    case standard = "standard"
    case unknown = "unknown"

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self = Priority(rawValue: raw) ?? .unknown
    }
}

public struct Metadata: Decodable {
    public let adId: String
    public let creativeId: String
    public let advertiserId: String?
    public let templateId: String
    public let placementId: String
    public let priority: Priority
    public let language: String?
    public let format: String?
    public let style: String?
    /// Render-level attribution key the engine mints per served creative (`impId,omitempty`);
    /// present for Journey serves, `nil` for normal ads. Read-only passthrough of the engine
    /// contract — the decrypted tracking token remains authoritative server-side.
    public let impId: String?
    // Video-specific metadata (2025-11-01+)
    public let duration: Int?
    public let aspectRatio: String?
    public let isSkippable: Bool?
    /// Seconds before a skippable video may be skipped (`skipOffsetSeconds,omitempty`).
    public let skipOffsetSeconds: Int?
    /// End-card presentation mode for video creatives (`endCardMode,omitempty`).
    public let endCardMode: String?
    /// The standard native format this creative is served as (`card`, `carousel`,
    /// `expandable_banner`, `branded_assets`, `standard_video`, `sponsored_pin_location`).
    /// Absent when the engine does not send it, never an empty string. Open-set: keep an
    /// unknown value verbatim.
    public let effectiveStandardFormatKey: String?
    /// The version of that standard format. Absent when not sent or not a whole number (a
    /// fractional value is not a version, so it is `nil`, never truncated).
    public let effectiveStandardFormatVersion: Int?
    /// Where the creative's template comes from: `admoai_standard` (the standard itself) or
    /// `based_on_standard` (an operator's template built on it). Open-set: an unknown value is
    /// kept verbatim, and absent is `nil`.
    public let templateSource: String?
    /// What a Branded Assets creative's assets are for (e.g. `vehicle_marker`). Absent when the
    /// engine does not send it (every other format), never an empty string. Open-set: an unknown
    /// value is kept verbatim.
    public let assetContext: String?
}

public struct Advertiser: Decodable {
    public let id: String?
    public let name: String?
    public let legalName: String?
    public let logoUrl: String?
}

public extension Advertiser {
    /// Empty advertiser, used as a tolerant fallback when the block is missing/malformed.
    init() {
        self.init(id: nil, name: nil, legalName: nil, logoUrl: nil)
    }
}

public struct Template: Decodable {
    public let key: String
    public let style: String?
}

public struct VastData: Decodable {
    public let tagUrl: String? // For vast_tag delivery
    public let xmlBase64: String? // For vast_xml delivery
}

public struct Tracking: Decodable {
    public let impressions: [TrackingItem]?
    public let clicks: [TrackingItem]?
    public let custom: [TrackingItem]?
    public let videoEvents: [TrackingItem]? // For JSON delivery video tracking
    /// Journey Takeover Ads: completion beacons, populated only for `custom_event`
    /// completion deals (one `{key,url}` entry). Fire once when the mapped action occurs.
    public let completions: [TrackingItem]?
    /// Third-party event trackers (agency ad servers such as CM360), served additively under
    /// `X-Decision-Version: 2025-11-01` and absent otherwise (the engine never sends `[]`).
    /// `fireImpression`/`fireClick` fan these out automatically through a credential-isolated
    /// dispatcher — publishers never fire them by hand. Not part of `TrackingType`: entries are
    /// matched by event semantics (`eventType`/`matchType`/`eventKey`), not addressed by key.
    public let thirdPartyTrackers: [ThirdPartyTracker]?
    /// The pair of the answer these beacons came from, appended when the SDK fires them. Never
    /// added to `thirdPartyTrackers`.
    var timingTag = DecisionTimingTag(nil)

    public func hasTrackingFor(type: TrackingType, key: String) -> Bool {
        switch type {
        case .impression:
            impressions?.contains { $0.key == key } ?? false
        case .click:
            clicks?.contains { $0.key == key } ?? false
        case .custom:
            custom?.contains { $0.key == key } ?? false
        case .videoEvent:
            videoEvents?.contains { $0.key == key } ?? false
        case .completion:
            completions?.contains { $0.key == key } ?? false
        }
    }

    public func getTrackingUrl(type: TrackingType, key: String) -> String? {
        switch type {
        case .impression:
            getImpressionUrl(key: key)
        case .click:
            getClickUrl(key: key)
        case .custom:
            getCustomUrl(key: key)
        case .videoEvent:
            getVideoEventUrl(key: key)
        case .completion:
            getCompletionUrl(key: key)
        }
    }

    public func getImpressionUrl(key: String) -> String? {
        impressions?.first { $0.key == key }?.url
    }

    public func getClickUrl(key: String) -> String? {
        clicks?.first { $0.key == key }?.url
    }

    public func getCustomUrl(key: String) -> String? {
        custom?.first { $0.key == key }?.url
    }

    public func getVideoEventUrl(key: String) -> String? {
        videoEvents?.first { $0.key == key }?.url
    }

    public func getCompletionUrl(key: String) -> String? {
        completions?.first { $0.key == key }?.url
    }
}

public extension Tracking {
    /// Empty tracking block, used as a tolerant fallback when the block is missing/malformed.
    init() {
        self.init(
            impressions: nil, clicks: nil, custom: nil, videoEvents: nil, completions: nil,
            thirdPartyTrackers: nil
        )
    }

    private enum CodingKeys: String, CodingKey {
        case impressions, clicks, custom, videoEvents, completions, thirdPartyTrackers
    }

    /// Tolerant decoder: every category drops malformed entries (via `SafelyDecodable`) so a
    /// single bad `{key,url}` never fails the whole response. Covers the new `completions`
    /// and `thirdPartyTrackers`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func list(_ key: CodingKeys) -> [TrackingItem]? {
            (try? c.decode([SafelyDecodable<TrackingItem>].self, forKey: key))?.compactMap(\.value)
        }
        self.init(
            impressions: list(.impressions),
            clicks: list(.clicks),
            custom: list(.custom),
            videoEvents: list(.videoEvents),
            completions: list(.completions),
            thirdPartyTrackers: (try? c.decode(
                [SafelyDecodable<ThirdPartyTracker>].self, forKey: .thirdPartyTrackers
            ))?
                .compactMap(\.value),
            timingTag: DecisionTimingTag(from: decoder)
        )
    }
}

public struct TrackingItem: Decodable, Equatable {
    public let key: String
    public let url: String
}

/// One fixed third-party tracker entry, exactly as the engine serialized it
/// (`tracking.thirdPartyTrackers[]`). Fields stay raw `String`s so decoding is tolerant of
/// values this SDK version does not know; semantic validation (event/match shape, HTTPS)
/// happens at fire time in `ThirdPartyTrackerDispatcher`, where invalid entries are dropped
/// individually with a sanitized log. The `url` is stored verbatim and either dispatched
/// byte-identically or discarded (a URL the platform parser cannot round-trip is never
/// fired mutated) — and it is never logged.
public struct ThirdPartyTracker: Decodable, Equatable {
    /// Public tracker id (`tpt_<ULID>`) — the only identifier ever allowed in logs.
    public let trackerId: String
    /// `"impression"` or `"click"`.
    public let eventType: String
    /// `"any"` or `"specific"`; present on click trackers only.
    public let matchType: String?
    /// Template click-event key; present on `specific` click trackers only.
    public let eventKey: String?
    /// Fixed HTTPS tracking URL, byte-identical to what the operator stored.
    public let url: String
}

public enum TrackingType: String {
    case impression = "impression"
    case click = "click"
    case custom = "custom"
    case videoEvent = "videoEvent"
    case completion = "completion"
}

public struct VerificationScriptResource: Decodable {
    public let vendorKey: String
    public let scriptUrl: String
    public let verificationParameters: String
}

// ---------------------------------------------------------------------------
// MARK: - Tolerant Reader (whole-response) — PR B

//
// Extends the Tolerant Reader posture from the Journey types (PR A) to the rest of the
// response tree so a future-version or partially-malformed response never throws. Rules:
//   • scalar/object fields use `try? c.decode(T.self, forKey:)` (handles absent, null, AND
//     wrong-type) with safe defaults — currently non-optional fields default to ""/empty
//     rather than widening to Optional, preserving source compatibility (non-breaking).
//   • list fields drop malformed/non-object entries via `SafelyDecodable` instead of failing
//     the whole array.
//   • custom `init(from:)` decoders live in extensions to preserve the synthesized
//     memberwise inits used elsewhere.
// ---------------------------------------------------------------------------

extension Decision {
    private enum TolerantKeys: String, CodingKey { case placement, creatives }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: TolerantKeys.self)
        self.placement = (try? c.decode(String.self, forKey: .placement)) ?? ""
        self.creatives =
            (try? c.decode([SafelyDecodable<Creative>].self, forKey: .creatives))?
                .compactMap(\.value)
    }
}

extension Content {
    private enum TolerantKeys: String, CodingKey { case key, value, type }

    /// Scalar-level tolerance: a retyped `key`/`type` degrades to `""` and a missing/malformed
    /// `value` degrades to a null `AnyCodable`, rather than dropping the whole entry at the
    /// array level. This preserves a usable content field (e.g. its `value`) when a future
    /// engine version only retypes `type`.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: TolerantKeys.self)
        self.key = (try? c.decode(String.self, forKey: .key)) ?? ""
        self.type = (try? c.decode(String.self, forKey: .type)) ?? ""
        self.value = (try? c.decode(AnyCodable.self, forKey: .value)) ?? AnyCodable(NSNull())
    }
}

extension Metadata {
    private enum TolerantKeys: String, CodingKey {
        case adId, creativeId, advertiserId, templateId, placementId, priority
        case language, format, style, impId, duration, aspectRatio, isSkippable
        case skipOffsetSeconds, endCardMode
        case effectiveStandardFormatKey, effectiveStandardFormatVersion, templateSource, assetContext
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: TolerantKeys.self)
        // Currently non-optional id fields default to "" (non-breaking; never throw).
        self.adId = (try? c.decode(String.self, forKey: .adId)) ?? ""
        self.creativeId = (try? c.decode(String.self, forKey: .creativeId)) ?? ""
        self.advertiserId = try? c.decode(String.self, forKey: .advertiserId)
        self.templateId = (try? c.decode(String.self, forKey: .templateId)) ?? ""
        self.placementId = (try? c.decode(String.self, forKey: .placementId)) ?? ""
        self.priority = (try? c.decode(Priority.self, forKey: .priority)) ?? .unknown
        self.language = try? c.decode(String.self, forKey: .language)
        self.format = try? c.decode(String.self, forKey: .format)
        self.style = try? c.decode(String.self, forKey: .style)
        self.impId = try? c.decode(String.self, forKey: .impId)
        // Accept an integer or a JSON number that decodes as Double.
        self.duration =
            (try? c.decode(Int.self, forKey: .duration))
                ?? (try? c.decode(Double.self, forKey: .duration)).map { Int($0) }
        self.aspectRatio = try? c.decode(String.self, forKey: .aspectRatio)
        self.isSkippable = try? c.decode(Bool.self, forKey: .isSkippable)
        self.skipOffsetSeconds =
            (try? c.decode(Int.self, forKey: .skipOffsetSeconds))
                ?? (try? c.decode(Double.self, forKey: .skipOffsetSeconds)).map { Int($0) }
        self.endCardMode = try? c.decode(String.self, forKey: .endCardMode)
        // Open-set strings, absent when the engine does not send them (it omits all three while
        // the standard formats are off). A wrong type is `nil`, never a throw.
        self.effectiveStandardFormatKey = try? c.decode(String.self, forKey: .effectiveStandardFormatKey)
        self.effectiveStandardFormatVersion =
            (try? c.decode(Int.self, forKey: .effectiveStandardFormatVersion))
                ?? (try? c.decode(Double.self, forKey: .effectiveStandardFormatVersion))
                .flatMap { $0 == $0.rounded() ? Int(exactly: $0) : nil }
        self.templateSource = try? c.decode(String.self, forKey: .templateSource)
        self.assetContext = try? c.decode(String.self, forKey: .assetContext)
    }
}

extension Advertiser {
    private enum TolerantKeys: String, CodingKey { case id, name, legalName, logoUrl }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: TolerantKeys.self)
        self.id = try? c.decode(String.self, forKey: .id)
        self.name = try? c.decode(String.self, forKey: .name)
        self.legalName = try? c.decode(String.self, forKey: .legalName)
        self.logoUrl = try? c.decode(String.self, forKey: .logoUrl)
    }
}

extension Template {
    private enum TolerantKeys: String, CodingKey { case key, style }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: TolerantKeys.self)
        self.key = (try? c.decode(String.self, forKey: .key)) ?? ""
        self.style = try? c.decode(String.self, forKey: .style)
    }
}

extension VastData {
    private enum TolerantKeys: String, CodingKey { case tagUrl, xmlBase64 }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: TolerantKeys.self)
        self.tagUrl = try? c.decode(String.self, forKey: .tagUrl)
        self.xmlBase64 = try? c.decode(String.self, forKey: .xmlBase64)
    }
}

extension VerificationScriptResource {
    private enum TolerantKeys: String, CodingKey { case vendorKey, scriptUrl, verificationParameters }

    /// `vendorKey` and `scriptUrl` are **structurally required** — without them an OM resource
    /// is unusable (nothing to identify/load), so they stay strict and a malformed one is
    /// dropped at the array level (`Creative` uses `SafelyDecodable`).
    ///
    /// `verificationParameters` is typed `any` by the engine. A plain string decodes verbatim; an
    /// object or array is re-encoded to compact JSON text rather than discarded. It previously
    /// collapsed any non-string to `""`, which silently dropped the vendor payload — the part IAS
    /// or DoubleVerify actually needs to attribute a measurement — while leaving a resource that
    /// still looked usable. Android already preserved it; this brings iOS in line.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: TolerantKeys.self)
        self.vendorKey = try c.decode(String.self, forKey: .vendorKey)
        self.scriptUrl = try c.decode(String.self, forKey: .scriptUrl)
        if let text = try? c.decode(String.self, forKey: .verificationParameters) {
            self.verificationParameters = text
        } else if let structured = try? c.decode(AnyCodable.self, forKey: .verificationParameters),
                  !(structured.value is NSNull),
                  let data = try? JSONEncoder().encode(structured),
                  let json = String(data: data, encoding: .utf8)
        {
            self.verificationParameters = json
        } else {
            self.verificationParameters = ""
        }
    }
}
