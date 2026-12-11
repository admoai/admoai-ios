import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(OSLog)
    import OSLog
#endif

/// Shared, mutable holder for the sticky Journey `sessionId`.
///
/// Exists so `AdMoai`'s value semantics do not fork the session across copies — see
/// ``AdMoai/sessionId``. `final class` + a lock rather than an actor because the accessors are
/// synchronous and called from `createRequestBuilder()`, which publishers invoke from any thread.
internal final class SessionBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?

    var sessionId: String? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set(_ newValue: String?) {
        lock.lock()
        defer { lock.unlock() }
        value = newValue
    }
}

// MARK: - AdMoai SDK

public struct AdMoai {
    private let client: AdMoaiClient
    public private(set) var config: SDKConfig
    public private(set) var appConfig: AppConfig
    public private(set) var deviceConfig: DeviceConfig
    /// Whether the app opted in to automatic device-category collection; `resetDeviceConfig()`
    /// keeps collecting when it did.
    private(set) var collectsDeviceCategory = false
    public private(set) var userConfig: UserConfig
    /// Fires canonical beacons. Never follows a redirect: a click's `302` is the engine
    /// recording it, and the app — not the SDK — opens the destination.
    private let session: BeaconSession
    /// The first-party beacon session, for tests that assert dispatch order (`@testable`).
    var beaconSession: BeaconSession {
        session
    }

    /// Fires `tracking.thirdPartyTrackers` through its own credential-isolated session —
    /// never through `session`, which carries the SDK User-Agent and Admoai headers.
    private let thirdPartyDispatcher: ThirdPartyTrackerDispatcher

    /// Journey Takeover Ads: sticky, publisher-owned session identifier inherited by every
    /// request builder created via ``createRequestBuilder()``. Rotate it explicitly with
    /// ``setSessionId(_:)``; the SDK never generates or mutates it on its own.
    ///
    /// Held in a reference box rather than stored inline. `AdMoai` is a struct, so storing the
    /// session as a plain `var` gave it value semantics: every copy — a `let` binding, a captured
    /// value in a closure, an instance passed to a view model — carried its own session, and a
    /// copy taken before a rotation kept the stale one. Journey progression depends on a single
    /// stable `sessionId` across every placement request in a trip, so a forked copy silently
    /// splits one journey into two on the engine. The box makes all copies share one session,
    /// which is what a publisher already assumes and what Flutter (a class) and Android (a
    /// singleton) both do.
    private let _session = SessionBox()
    /// The interactive-experience opt-in, shared by every copy — see ``enableInteractiveExperiences(valueProvider:)``.
    internal let interactiveExperienceBox = InteractiveExperienceBox()
    /// Sponsored Pin view URLs already fired, shared by every copy — see ``trackPointView(_:)``.
    internal let pinViewLedger = ViewBeaconLedger()
    /// Carousel slide view URLs already fired, shared by every copy — see ``trackSlideView(_:)``.
    /// Its own instance so slide capacity never competes with pins'.
    internal let slideViewLedger = ViewBeaconLedger()
    /// Serializes a slide's view claim + dispatch with slide clicks, so the view is always
    /// dispatched before a click (BR-SDK-05) even when two threads race. Shared by every copy
    /// (a reference type, like the ledger); reentrant because a click calls ``trackSlideView(_:)``.
    internal let slideDispatchLock = NSRecursiveLock()
    /// The recent answers' first-party URLs, so a URL fired through ``fireTracking(url:)`` can carry
    /// its answer's timing pair (bounded, expiring, in memory only). Shared by every copy.
    internal let decisionTimings = DecisionTimingRegistry()

    public init(
        config: SDKConfig,
        userConfig: UserConfig? = nil,
        sessionId: String? = nil
    ) {
        self.config = config
        self.appConfig = .systemDefault()
        self.deviceConfig = .systemDefault()
        self.userConfig = userConfig ?? .clear()
        self._session.set(AdMoai.normalizedSessionId(sessionId, logger: config.logger))

        self.client = AdMoaiClient(
            baseURL: config.baseUrl,
            apiVersion: config.apiVersion,
            defaultLanguage: config.defaultLanguage,
            sessionConfiguration: config.sessionConfiguration,
            logger: config.logger
        )

        self.session = BeaconSession(configuration: config.sessionConfiguration)
        self.thirdPartyDispatcher = ThirdPartyTrackerDispatcher(
            protocolClasses: config.sessionConfiguration.protocolClasses,
            logger: config.logger
        )
    }

    // MARK: - App Configuration

    public mutating func setAppConfig(
        name: String? = nil,
        version: String? = nil,
        buildNumber: String? = nil,
        identifier: String? = nil,
        language: String? = nil
    ) {
        let current = appConfig
        self.appConfig = AppConfig(
            name: name ?? current.name,
            version: version ?? current.version,
            buildNumber: buildNumber ?? current.buildNumber,
            identifier: identifier ?? current.identifier,
            language: language ?? current.language
        )
    }

    public mutating func clearAppConfig() {
        self.appConfig = .clear()
    }

    public mutating func resetAppConfig() {
        self.appConfig = .systemDefault()
    }

    // MARK: - Device Configuration

    public mutating func setDeviceConfig(
        id: String? = nil,
        model: String? = nil,
        manufacturer: String? = nil,
        os: String? = nil,
        osVersion: String? = nil,
        timezone: String? = nil,
        language: String? = nil
    ) {
        let current = deviceConfig
        self.deviceConfig = DeviceConfig(
            id: id ?? current.id,
            model: model ?? current.model,
            manufacturer: manufacturer ?? current.manufacturer,
            os: os ?? current.os,
            osVersion: osVersion ?? current.osVersion,
            timezone: timezone ?? current.timezone,
            language: language ?? current.language,
            carrier: current.carrier,
            categoryOverride: current.categoryOverride,
            categoryProvider: current.categoryProvider
        )
    }

    /// States the device's mobile carrier; `nil` removes it. Trimmed, and blanks or placeholders
    /// (`--`, `unknown`, `wifi`, `wi-fi`) are treated as absent. iOS never collects it on its own.
    ///
    /// The carrier is the operator name of the data subscription the device is registered on now,
    /// as the operator displays it: not the Wi-Fi provider, not the home SIM's brand while roaming.
    /// Not targetable in V1.
    ///
    /// Do not call it until AdMoai has enabled audience signals for your workspace: until then the
    /// engine refuses `device.carrier` with HTTP 400 / `10009`, and the whole request gets no ads
    /// (thrown as ``APIError/requestRejected(status:errors:)``).
    public mutating func setDeviceCarrier(_ carrier: String?) {
        deviceConfig = deviceConfig.with(carrier: carrier, categoryOverride: deviceConfig.categoryOverride)
    }

    /// Opts in to automatic device-category collection: requests then carry the category the
    /// platform reports (phone idiom → `phone`, pad idiom → `tablet`, Mac, TV, CarPlay, Vision and
    /// iOS apps on a Mac → `other`, absent when the platform cannot classify the device).
    ///
    /// Off by default: a workspace whose audience-signals contract is off refuses
    /// `device.category`, so enable it once AdMoai has confirmed the contract is on for your
    /// workspace. `clearDeviceConfig()` pauses collection until `resetDeviceConfig()` (or this call), and a
    /// category set with `setDeviceCategory(_:)` always wins.
    public mutating func enableDeviceCategoryCollection() {
        collectsDeviceCategory = true
        deviceConfig = deviceConfig.with(categoryProvider: currentDeviceCategory)
    }

    /// States the device category, overriding the collected value when collection is enabled.
    /// `nil` removes it: the category is then absent, with no fallback to the collected value,
    /// until `resetDeviceConfig()` discards the override (and collects again if enabled).
    public mutating func setDeviceCategory(_ category: DeviceCategory?) {
        deviceConfig = deviceConfig.with(
            carrier: deviceConfig.carrier,
            categoryOverride: category.map(DeviceConfig.CategoryOverride.value) ?? .absent
        )
    }

    public mutating func clearDeviceConfig() {
        self.deviceConfig = .clear()
    }

    public mutating func resetDeviceConfig() {
        self.deviceConfig = .systemDefault(categoryProvider: collectsDeviceCategory ? currentDeviceCategory : nil)
    }

    // MARK: - User Configuration

    public mutating func setUserConfig(
        id: String? = nil,
        ip: String? = nil,
        timezone: String? = nil,
        consent: User.Consent? = nil
    ) {
        let current = userConfig
        if let id, id != current.id {
            interactiveExperienceBox.userDidChange()
        }
        self.userConfig = UserConfig(
            id: id ?? current.id,
            ip: ip ?? current.ip,
            timezone: timezone ?? current.timezone,
            consent: consent ?? current.consent
        )
    }

    public mutating func clearUserConfig() {
        if userConfig.id != nil {
            interactiveExperienceBox.userDidChange()
        }
        self.userConfig = .clear()
    }

    // MARK: - Journey Session

    /// The current sticky Journey `sessionId`, normalized to wire form (trimmed; `nil` when blank).
    ///
    /// Shared across copies of this `AdMoai` value — see ``SessionBox``.
    public var sessionId: String? {
        _session.sessionId
    }

    /// Rotates the sticky Journey `sessionId` inherited by future request builders.
    /// The value is normalized to wire form (trimmed; blank → `nil`) so the stored value
    /// matches what is sent. Rotation is entirely publisher-driven.
    ///
    /// No longer `mutating`: the session lives in a reference box, so rotating it does not mutate
    /// the struct. That also means it can be called on a `let`-bound `AdMoai`, which removes the
    /// `var`-vs-`let` friction publishers hit when holding the SDK as a stored property.
    public func setSessionId(_ sessionId: String?) {
        _session.set(AdMoai.normalizedSessionId(sessionId, logger: config.logger))
    }

    public func clearSessionId() {
        _session.set(nil)
    }

    /// Normalizes a raw `sessionId` to wire form (trim; blank → `nil`) and emits a PII-safe
    /// warning when it would be rejected by the engine. Never logs the value itself.
    private static func normalizedSessionId(_ raw: String?, logger: Logger) -> String? {
        if let reason = DecisionRequest.journeySessionIdRejectionReason(raw) {
            logger.warning("Journey sessionId will be ignored by the engine: \(reason, privacy: .public)")
        }
        return DecisionRequest.normalizedSessionId(raw)
    }

    // MARK: - SDK Operations

    public func createRequestBuilder() -> DecisionRequestBuilder {
        DecisionRequestBuilder(
            appConfig: appConfig,
            deviceConfig: deviceConfig,
            userConfig: userConfig,
            sessionId: _session.sessionId,
            apiVersion: config.apiVersion,
            logger: config.logger,
            interactiveExperienceBox: interactiveExperienceBox
        )
    }

    /// - Throws: ``SDKError/noPlacements`` when the request carries no placements — the engine
    ///   rejects that with a 422, so failing here avoids a pointless round-trip and gives the
    ///   caller a typed error, matching Android's `AdMoaiConfigurationException`.
    ///
    ///   The guard lives here rather than in `DecisionRequestBuilder.build()` (where Android has
    ///   it) purely because making `build()` `throws` would force `try` on 80 existing call sites
    ///   for no behavioural gain. What a publisher observes is identical on all three SDKs: a
    ///   typed error, raised before any network activity.
    public func requestAds(_ request: DecisionRequest) async throws -> APIResponse<DecisionResponse> {
        try Self.validate(request)
        let response = try await client.requestDecision(request)
        if let timing = response.decisionTiming {
            decisionTimings.remember(Self.firstPartyURLs(in: response.body.data ?? []), timing: timing)
        }
        return response
    }

    /// Every first-party tracking URL an answer holds: the creatives' own lists, their matched
    /// points' and slides'. Third-party trackers and VAST addresses are never among them.
    static func firstPartyURLs(in decisions: [Decision]) -> [String] {
        var urls: [String] = []
        func add(_ items: [TrackingItem]?) {
            urls += (items ?? []).map(\.url)
        }
        for creative in decisions.flatMap({ $0.creatives ?? [] }) {
            let tracking = creative.tracking
            [tracking.impressions, tracking.clicks, tracking.custom, tracking.videoEvents, tracking.completions]
                .forEach(add)
            for point in creative.matchedPoints {
                add(point.tracking?.views)
                add(point.tracking?.taps)
                add(point.tracking?.clicks)
            }
            for slide in creative.slides {
                add(slide.tracking?.views)
                add(slide.tracking?.clicks)
            }
        }
        return urls
    }

    public func getHttpRequest(_ request: DecisionRequest) throws -> HTTPRequest {
        try Self.validate(request)
        return try client.getDecisionRequest(request)
    }

    private static func validate(_ request: DecisionRequest) throws {
        guard !request.placements.isEmpty else { throw SDKError.noPlacements }
    }

    // MARK: - Tracking

    /// Fires a server-provided tracking URL verbatim (fire-and-forget GET).
    ///
    /// The engine's tracking URLs are opaque (`…/v1/tracking?e=<encrypted token>`); the SDK
    /// never reconstructs them. `GET /v1/tracking` version-routes on `X-Tracking-Version`
    /// and ignores `X-Decision-Version` — sending the wrong header silently falls back to a
    /// legacy handler that skips Journey completion, so this sends `X-Tracking-Version`.
    /// Whether `url` is an absolute http(s) URL with a host — the only shape a canonical
    /// beacon the engine minted can have. Shared by ``fireTracking(url:)``'s guard and the
    /// fan-out gate in ``fireImpression(tracking:key:)``/``fireClick(tracking:key:)``, so
    /// third-party trackers can never fire when the canonical beacon was rejected.
    private static func isAbsoluteHttpURL(_ url: String) -> Bool {
        guard let parsed = URL(string: url),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              parsed.host != nil
        else { return false }
        return true
    }

    ///
    /// When `url` is exactly one first-party URL of one recent answer this SDK instance still
    /// remembers, the SDK adds that answer's timing values to it; otherwise it is fired as given.
    public func fireTracking(url: String) {
        dispatchTracking(url: url, timing: decisionTimings.timing(for: url), completion: nil)
    }

    /// A first-party beacon of an answer whose pair is `timing` (`nil`: fired as given).
    private func fire(_ url: String, _ timing: DecisionTimingTag?) {
        dispatchTracking(url: url, timing: timing?.timing, completion: nil)
    }

    /// ``fireTracking(url:)`` with an outcome, for the callers that retry. `completion` is called
    /// once: `false` for an invalid URL (nothing was sent) or a failed send, see ``BeaconSession/fire(_:completion:)``.
    ///
    /// `timing` is appended after the URL is validated; the URL is never logged, with or without it.
    internal func dispatchTracking(
        url: String,
        timing: DecisionTiming? = nil,
        formLoadMs: Int64? = nil,
        completion: ((Bool) -> Void)?
    ) {
        // Require an absolute http(s) URL — `URL(string:)` alone accepts relative/scheme-less
        // strings. On failure, log a redacted reason only; NEVER log the URL/query, which
        // carries the sensitive opaque `e=` token.
        guard Self.isAbsoluteHttpURL(url), let givenURL = URL(string: url)
        else {
            config.logger.error("Ignoring invalid tracking URL (expected an absolute http(s) URL)")
            completion?(false)
            return
        }
        // A URL the platform cannot parse once the values are added is fired as given.
        let parsedURL = timing.flatMap { URL(string: $0.appended(to: url, formLoadMs: formLoadMs)) } ?? givenURL
        var request = URLRequest(
            url: parsedURL,
            timeoutInterval: config.sessionConfiguration.timeoutIntervalForRequest
        )
        if let defaultLanguage = config.defaultLanguage {
            request.setValue(defaultLanguage, forHTTPHeaderField: "Accept-Language")
        }
        if let apiVersion = config.apiVersion {
            request.setValue(apiVersion, forHTTPHeaderField: "X-Tracking-Version")
        }
        session.fire(request, completion: completion)
    }

    /// Fires the canonical impression beacon and fans out every third-party impression
    /// tracker (`tracking.thirdPartyTrackers`) exactly once, through the credential-isolated
    /// dispatcher. A key with no canonical impression URL fires nothing — canonical or
    /// third-party — so third-party counts can never exceed ours.
    public func fireImpression(tracking: Tracking, key: String = "default") {
        guard let url = tracking.getImpressionUrl(key: key) else { return }
        fire(url, tracking.timingTag)
        // Fan out only when the canonical beacon actually fired — a rejected canonical URL
        // must not leave third-party counts above ours.
        guard Self.isAbsoluteHttpURL(url) else { return }
        fireThirdPartyTrackers(tracking, event: .impression)
    }

    /// Fires the canonical click beacon and fans out matching third-party click trackers:
    /// `any`-click trackers on every valid key, `specific` trackers only when `key` equals
    /// their `eventKey`. A key with no canonical click URL fires nothing at all.
    public func fireClick(tracking: Tracking, key: String = "default") {
        guard let url = tracking.getClickUrl(key: key) else { return }
        fire(url, tracking.timingTag)
        guard Self.isAbsoluteHttpURL(url) else { return }
        fireThirdPartyTrackers(tracking, event: .click(key: key))
    }

    private func fireThirdPartyTrackers(_ tracking: Tracking, event: ThirdPartyTrackerEvent) {
        guard let trackers = tracking.thirdPartyTrackers, !trackers.isEmpty else { return }
        thirdPartyDispatcher.dispatch(trackers, event: event)
    }

    // MARK: - Sponsored Pin point tracking

    /// Reports that one pin became **visible to the user** (`pin_view`). Free.
    ///
    /// **Returning a point is not seeing it. Rendering a point is not seeing it.** The SDK
    /// draws no map and cannot know whether a pin is clustered, behind a sheet or scrolled off
    /// screen, so it never fires this for you — call it from whatever your map tells you about
    /// visibility. Firing on parse would report views of pins nobody saw.
    ///
    /// Pin views are **in addition to** the creative's own impression, never summed into it:
    /// one served creative is one impression however many pins it shows.
    ///
    /// **Once per decision response.** A pin is reported the first time it is shown for the
    /// response that returned it; calling this again for the same point — a re-render, a zoom,
    /// a cluster expanding — sends nothing. A new decision response returning the same location
    /// carries a new view URL and is reported again. The SDK remembers the last 500 view URLs
    /// (ten full responses), and a view is never retried: a beacon that failed to send is not
    /// re-sent on the next render. Taps and clicks are never de-duplicated.
    public func trackPointView(_ point: MatchedPoint) {
        guard let views = point.tracking?.views else { return }
        for item in views where pinViewLedger.claim(item.url) {
            fire(item.url, point.tracking?.timingTag)
        }
    }

    /// Reports that the user **tapped the marker** (`pin_tap`). Free.
    ///
    /// **A tap is not a click.** The user tapping a marker and a detail card opening is this
    /// and nothing else. Only when they go on to activate the destination does
    /// ``trackPointClick(_:)`` apply — calling that one for a card opening charges the
    /// advertiser for someone who only looked.
    public func trackPointTap(_ point: MatchedPoint) {
        fireAll(point.tracking?.taps, point.tracking?.timingTag)
    }

    /// Reports that the user **activated the pin's destination** (`click`). Billable at the
    /// campaign's CPC, attributed to this location.
    ///
    /// Fire this **instead of** ``fireClick(tracking:key:)`` for the same action, never in
    /// addition — both would count and charge it twice. Navigate to ``MatchedPoint/clickUrl``
    /// verbatim; the engine has already resolved which URL this pin should open.
    ///
    /// Third-party trackers do not fan out per point, so this fires the point's beacons only.
    public func trackPointClick(_ point: MatchedPoint) {
        fireAll(point.tracking?.clicks, point.tracking?.timingTag)
    }

    /// Reports that several pins became visible at once (`pin_view` each) — the bulk form of
    /// ``trackPointView(_:)``, for the usual case of a map drawing a screenful.
    ///
    /// Follows the same once-per-decision-response rule: call it on every render with whatever
    /// is visible, and only pins not yet reported for their response send anything. A point
    /// named twice in one call is reported once.
    ///
    /// There is deliberately no bulk tap or bulk click. Each of those is one user gesture, so
    /// a plural form could only report something that did not happen — and for clicks, bill
    /// for it.
    public func trackPointViews(_ points: [MatchedPoint]) {
        points.forEach(trackPointView)
    }

    // MARK: - Carousel slide tracking

    /// Reports that one slide became **visible to the user** (`slide_view`). Free.
    ///
    /// **Returning a slide is not showing it.** You decide when a slide counts as viewed — the
    /// platform's rule is 50 % of it visible for one continuous second — and call this then.
    /// The SDK draws nothing and never fires on its own.
    ///
    /// **Once per served instance.** A slide is reported the first time it is shown for the
    /// decision response that returned it; scrolling back to it or re-rendering sends nothing.
    /// A new response carries new signed view URLs and is reported again. A view is never
    /// retried.
    ///
    /// Sends only the slide's `slide_view` entries. Any other view-type entry a template adds
    /// to the slide is never sent by this helper.
    ///
    /// Trackers stay attached to their slide: pass the ``Slide`` you rendered, never the
    /// creative. A slide served without tracking is a no-op.
    public func trackSlideView(_ slide: Slide) {
        slideDispatchLock.lock()
        defer { slideDispatchLock.unlock() }
        let views = (slide.tracking?.views ?? []).filter { $0.key == Self.slideViewKey }
        for item in views where slideViewLedger.claim(item.url) {
            fire(item.url, slide.tracking?.timingTag)
        }
    }

    /// Reports several slides becoming visible at once — the bulk form of
    /// ``trackSlideView(_:)``, with the same once-per-response rule.
    public func trackSlideViews(_ slides: [Slide]) {
        slides.forEach(trackSlideView)
    }

    /// Reports that the user **activated a slide** (`click`). Billable.
    ///
    /// A click on a slide that was not reported as viewed yet sends the slide's `slide_view`
    /// first, then the slide's `default` click and nothing else: click entries a template adds
    /// under other keys are never sent by this helper. Every click then also fans out the
    /// creative's third-party click trackers that apply to `default` once. A slide with no
    /// `default` click counts its view only: no click and no fan-out.
    ///
    /// **Do not route a slide tap through ``fireClick(tracking:key:)``**: a Carousel has no
    /// creative-level click, so that sends nothing.
    public func trackSlideClick(_ slide: Slide, in creative: Creative) {
        slideDispatchLock.lock()
        defer { slideDispatchLock.unlock() }
        // A tap proves the slide was on screen, so its view counts (once) even when the slide
        // carries no click tracker; a click the slide cannot record sends no click and no fan-out.
        trackSlideView(slide)
        let clicks = (slide.tracking?.clicks ?? []).filter { $0.key == Self.slideDefaultClickKey }
        guard !clicks.isEmpty else { return }
        for item in clicks {
            fire(item.url, slide.tracking?.timingTag)
        }
        // One fan-out per click, whatever number of `default` beacons the slide carries, and only
        // when one of them was actually valid (same rule as `fireClick`).
        guard clicks.contains(where: { Self.isAbsoluteHttpURL($0.url) }) else { return }
        fireThirdPartyTrackers(creative.tracking, event: .click(key: Self.slideDefaultClickKey))
    }

    /// Reports that the Carousel **moved to a slide**, and who moved it. Free.
    ///
    /// Call it once each time a different slide settles on screen after the first one, from the
    /// pager's "page changed" callback (not on every scroll frame):
    ///
    /// - ``SlideChange/user``: the rider moved it — a drag, a swipe, an arrow or a dot.
    /// - ``SlideChange/automatic``: your app moved it on its own — an auto-play timer, never a
    ///   move the rider asked for with an arrow or a dot.
    ///
    /// It sends the slide's pending `slide_view` first (exactly what ``trackSlideView(_:)``
    /// sends, so never call both for the same move), then the slide's `slide_swipe` for a rider's
    /// move or `slide_auto_swipe` for an automatic one. Each is sent **once per slide per decision
    /// response**: moving back to a slide, or looping through the Carousel again, sends nothing
    /// more. A new response carries new signed URLs and counts again.
    ///
    /// The first slide shown when the Carousel appears is a view, not a move: report it with
    /// ``trackSlideView(_:)``.
    ///
    /// A swipe is never billed and never fires a third-party tracker. A slide served without the
    /// swipe tracker (an older engine) sends its view only; nothing fails.
    public func trackSlideChange(to slide: Slide, by change: SlideChange) {
        slideDispatchLock.lock()
        defer { slideDispatchLock.unlock() }
        // The view first, under the same lock, so a swipe never reaches the network before the
        // view of its slide (the same rule a click follows).
        trackSlideView(slide)
        let key = change == .user ? Self.slideSwipeKey : Self.slideAutoSwipeKey
        let swipes = (slide.tracking?.views ?? []).filter { $0.key == key }
        for item in swipes where slideViewLedger.claim(item.url) {
            fire(item.url, slide.tracking?.timingTag)
        }
    }

    private static let slideViewKey = "slide_view"
    private static let slideSwipeKey = "slide_swipe"
    private static let slideAutoSwipeKey = "slide_auto_swipe"
    private static let slideDefaultClickKey = "default"

    // MARK: - Standard format custom events

    /// Reports that a Tap-to-expand creative actually expanded (custom event `expand`). Not a
    /// click: no click is sent and no third-party click tracker fires.
    public func fireExpand(tracking: Tracking) {
        fireCustomEvent(tracking: tracking, key: "expand")
    }

    /// Reports that an expanded creative was closed (custom event `close`). Not a click.
    public func fireClose(tracking: Tracking) {
        fireCustomEvent(tracking: tracking, key: "close")
    }

    /// Reports that the user tapped a Branded Assets asset (custom event `asset_tap`). Not a
    /// click: use ``fireClick(tracking:key:)`` for the creative's destination.
    public func fireAssetTap(tracking: Tracking) {
        fireCustomEvent(tracking: tracking, key: "asset_tap")
    }

    private func fireAll(_ items: [TrackingItem]?, _ timing: DecisionTimingTag?) {
        guard let items else { return }
        for item in items {
            fire(item.url, timing)
        }
    }

    /// Fires a custom-event tracking beacon by key (fire-and-forget).
    ///
    /// Canonical name across all three SDKs (Android `fireCustomEvent`, Flutter
    /// `fireCustomEvent`). ``fireCustom(tracking:key:)`` remains as a deprecated forwarding
    /// alias so existing integrations keep compiling.
    public func fireCustomEvent(tracking: Tracking, key: String) {
        if let url = tracking.getCustomUrl(key: key) {
            fire(url, tracking.timingTag)
        }
    }

    /// Deprecated alias for ``fireCustomEvent(tracking:key:)``.
    ///
    /// Renamed for cross-SDK parity; kept as a forwarding alias (not removed) because a
    /// rename alone would stop existing integrations from compiling on upgrade.
    @available(*, deprecated, renamed: "fireCustomEvent(tracking:key:)")
    public func fireCustom(tracking: Tracking, key: String) {
        fireCustomEvent(tracking: tracking, key: key)
    }

    public func fireVideoEvent(tracking: Tracking, key: String) {
        if let url = tracking.getVideoEventUrl(key: key) {
            fire(url, tracking.timingTag)
        }
    }

    /// Fires a Journey `custom_event` completion beacon once, verbatim.
    ///
    /// Only for `custom_event` completion deals (`creative.tracking.completions[key]`). For
    /// `final_stage` completions there is no URL to fire — the engine records completion at
    /// decision time (check `creative.isJourneyCompletion`).
    ///
    /// Warns (never crashes) when `apiVersion` is unset (the callback would hit the legacy
    /// tracking handler and the completion would silently NOT record — billing-critical), and
    /// when a non-empty `completions` list has no entry matching `key`.
    public func fireCompletion(tracking: Tracking, key: String) {
        // Resolve the URL first. The apiVersion warning is billing-critical but only meaningful
        // when something is actually about to be fired: warning on a final_stage creative (which
        // legitimately carries no completions) trained publishers to ignore it, and Android and
        // Flutter both warn only on the firing path.
        guard let url = tracking.getCompletionUrl(key: key) else {
            if tracking.completions?.isEmpty == false {
                config.logger.warning(
                    "fireCompletion: no completion URL matched key '\(key, privacy: .public)'; nothing was fired."
                )
            }
            return
        }
        if config.apiVersion == nil {
            config.logger.warning(
                "fireCompletion called with no SDKConfig.apiVersion set: the tracking callback will route to the legacy handler and the Journey completion will NOT be recorded. Set apiVersion to the Journey engine version (e.g. \"2025-11-01\")."
            )
        }
        fire(url, tracking.timingTag)
    }
}
