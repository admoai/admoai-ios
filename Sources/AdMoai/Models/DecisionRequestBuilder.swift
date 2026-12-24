import Foundation
#if canImport(OSLog)
    import OSLog
#endif

/// Errors thrown by the SDK before a network request is made.
public enum SDKError: Error, CustomStringConvertible, Equatable {
    /// `minConfidence` was outside the valid range `[0.0, 1.0]`.
    case invalidMinConfidence(Double)

    /// A decision request was submitted with no placements. The engine rejects this with a 422,
    /// so the SDK fails locally instead of spending a network round-trip to learn it.
    case noPlacements

    /// A Sponsored Pin search named a point off the globe.
    case invalidDistanceCoordinate(latitude: Double, longitude: Double)

    /// A Sponsored Pin radius search named a radius of zero or less. The ceiling is NOT
    /// checked here: it is server policy, and an SDK that hard-codes it refuses what a newer
    /// engine would accept.
    case invalidDistanceRadius(Double)

    /// A Sponsored Pin bounds search named a rectangle that encloses nothing.
    case invalidDistanceBounds(String)

    /// A Sponsored Pin search named a limit of zero or less. The limit narrows the campaign's
    /// own cap; asking for none of it is a bug, not a way to ask for all of it.
    case invalidDistanceLimit(Int)

    /// A publisher segment code did not match `^[a-zA-Z0-9_]+$`. The builder was left unchanged.
    case invalidPublisherSegment(String)

    public var description: String {
        switch self {
        case let .invalidPublisherSegment(code):
            "Invalid publisher segment code \"\(code)\": codes must match ^[a-zA-Z0-9_]+$ (letters, digits, underscore; no spaces). The builder was left unchanged."
        case let .invalidMinConfidence(value):
            "minConfidence must be in [0.0, 1.0], got \(value)"
        case .noPlacements:
            "At least one placement is required"
        case let .invalidDistanceCoordinate(latitude, longitude):
            "distance latitude must be in [-90, 90] and longitude in [-180, 180], got (\(latitude), \(longitude))"
        case let .invalidDistanceRadius(value):
            "distance radius must be greater than 0 metres, got \(value)"
        case let .invalidDistanceBounds(reason):
            "distance bounds \(reason)"
        case let .invalidDistanceLimit(value):
            "distance limit must be greater than 0, got \(value)"
        }
    }
}

public class DecisionRequestBuilder {
    private var placements: [Placement] = []
    private var targeting: Targeting?
    private var user: User?
    private var device: Device?
    private var app: App?
    private var collectAppData: Bool = true
    private var collectDeviceData: Bool = true

    // Journey Takeover Ads request context.
    private var sessionId: String?
    private var journeyOpt: JourneyOpt?

    private let appConfig: AppConfig
    private let deviceConfig: DeviceConfig
    private let userConfig: UserConfig
    private let logger: Logger?
    private let apiVersion: String?
    private let interactiveExperienceBox: InteractiveExperienceBox?

    internal init(
        appConfig: AppConfig,
        deviceConfig: DeviceConfig,
        userConfig: UserConfig,
        sessionId: String? = nil,
        apiVersion: String? = nil,
        logger: Logger? = nil,
        interactiveExperienceBox: InteractiveExperienceBox? = nil
    ) {
        self.appConfig = appConfig
        self.deviceConfig = deviceConfig
        self.userConfig = userConfig
        // Seeded sticky value is already normalized by AdMoai; normalize defensively anyway.
        self.sessionId = DecisionRequest.normalizedSessionId(sessionId)
        self.apiVersion = apiVersion
        self.logger = logger
        self.interactiveExperienceBox = interactiveExperienceBox

        self.app = App(
            name: appConfig.name,
            version: appConfig.version,
            buildNumber: appConfig.buildNumber,
            identifier: appConfig.identifier,
            language: appConfig.language
        )

        self.device = Device(
            id: deviceConfig.id,
            model: deviceConfig.model,
            manufacturer: deviceConfig.manufacturer,
            os: deviceConfig.os,
            osVersion: deviceConfig.osVersion,
            timezone: deviceConfig.timezone,
            language: deviceConfig.language,
            carrier: deviceConfig.carrier,
            // Read when the request is built (`deviceForBuild()`), never captured here.
            category: nil
        )

        self.user = User(
            id: userConfig.id,
            ip: userConfig.ip,
            timezone: userConfig.timezone,
            consent: userConfig.consent
        )
    }

    // Placement methods
    public func addPlacement(
        key: String,
        count: Int? = nil,
        format: Format? = nil,
        advertiserId: String? = nil,
        templateId: String? = nil
    ) -> DecisionRequestBuilder {
        let placement = Placement(
            key: key,
            count: count,
            format: format,
            advertiserId: advertiserId,
            templateId: templateId
        )
        placements.append(placement)
        return self
    }

    public func addPlacement(_ placement: Placement) -> DecisionRequestBuilder {
        placements.append(placement)
        return self
    }

    // Targeting methods
    public func setGeoTargeting(_ geoNameIds: [Int]?) -> DecisionRequestBuilder {
        let geoNameIds = Self.dedupedGeo(geoNameIds)
        if targeting == nil {
            targeting = Targeting(geo: geoNameIds)
        } else {
            targeting = Targeting(
                geo: geoNameIds,
                location: targeting?.location,
                destination: targeting?.destination,
                custom: targeting?.custom,
                distance: targeting?.distance
            )
        }
        return self
    }

    public func addGeoTargeting(_ geoNameId: Int) -> DecisionRequestBuilder {
        var currentGeo = targeting?.geo ?? []
        currentGeo.append(geoNameId)
        return setGeoTargeting(currentGeo)
    }

    /// Removes duplicate geoname ids, keeping first-seen order.
    ///
    /// Location, destination and custom targeting were all already deduplicated here; geo was the
    /// one that was not, so the same list produced a different request body on Android (which
    /// dedupes) than on iOS. Geo is evaluated as ANY, so duplicates never changed the decision —
    /// but an SDK should not send a payload that differs by platform for identical input.
    private static func dedupedGeo(_ ids: [Int]?) -> [Int]? {
        guard let ids else { return nil }
        var seen = Set<Int>()
        return ids.filter { seen.insert($0).inserted }
    }

    public func clearGeoTargeting() -> DecisionRequestBuilder {
        if targeting != nil {
            targeting = Targeting(
                geo: nil,
                location: targeting?.location,
                destination: targeting?.destination,
                custom: targeting?.custom,
                distance: targeting?.distance
            )
        }
        return self
    }

    public func setLocationTargeting(_ locations: [Targeting.LocationCoordinate]?)
        -> DecisionRequestBuilder
    {
        let uniqueLocations = locations?.reduce(into: [Targeting.LocationCoordinate]()) {
            result, coordinate in
            let exists = result.contains { existing in
                existing.latitude == coordinate.latitude
                    && existing.longitude == coordinate.longitude
            }
            if !exists {
                result.append(coordinate)
            }
        }

        if targeting == nil {
            targeting = Targeting(location: uniqueLocations)
        } else {
            targeting = Targeting(
                geo: targeting?.geo,
                location: uniqueLocations,
                destination: targeting?.destination,
                custom: targeting?.custom,
                distance: targeting?.distance
            )
        }
        return self
    }

    /// Sets the destination targeting list, replacing any previous destinations.
    ///
    /// - Throws: ``SDKError/invalidMinConfidence(_:)`` if any coordinate's `minConfidence`
    ///   is outside `[0.0, 1.0]`.
    @discardableResult
    public func setDestinationTargeting(_ destinations: [Targeting.DestinationCoordinate]?) throws
        -> DecisionRequestBuilder
    {
        if let destinations {
            for coord in destinations {
                guard (0.0 ... 1.0).contains(coord.minConfidence) else {
                    throw SDKError.invalidMinConfidence(coord.minConfidence)
                }
            }
        }

        let uniqueDestinations = destinations?.reduce(into: [Targeting.DestinationCoordinate]()) {
            result, coordinate in
            let exists = result.contains { existing in
                existing.latitude == coordinate.latitude
                    && existing.longitude == coordinate.longitude
                    && existing.minConfidence == coordinate.minConfidence
            }
            if !exists {
                result.append(coordinate)
            }
        }

        if targeting == nil {
            targeting = Targeting(destination: uniqueDestinations)
        } else {
            targeting = Targeting(
                geo: targeting?.geo,
                location: targeting?.location,
                destination: uniqueDestinations,
                custom: targeting?.custom,
                distance: targeting?.distance
            )
        }
        return self
    }

    public func addLocationTargeting(latitude: Double, longitude: Double) -> DecisionRequestBuilder {
        var currentLocations = targeting?.location ?? []
        currentLocations.append((latitude: latitude, longitude: longitude))
        return setLocationTargeting(currentLocations)
    }

    public func addLocationTargeting(_ latitude: Double, _ longitude: Double)
        -> DecisionRequestBuilder
    {
        addLocationTargeting(latitude: latitude, longitude: longitude)
    }

    /// Appends a destination coordinate to the targeting list.
    ///
    /// - Throws: ``SDKError/invalidMinConfidence(_:)`` when `minConfidence` is outside `[0.0, 1.0]`.
    @discardableResult
    public func addDestinationTargeting(latitude: Double, longitude: Double, minConfidence: Double)
        throws -> DecisionRequestBuilder
    {
        var currentDestinations = targeting?.destination ?? []
        currentDestinations.append(
            (latitude: latitude, longitude: longitude, minConfidence: minConfidence)
        )
        return try setDestinationTargeting(currentDestinations)
    }

    /// Unlabelled convenience overload of ``addDestinationTargeting(latitude:longitude:minConfidence:)``.
    ///
    /// - Throws: ``SDKError/invalidMinConfidence(_:)`` when `minConfidence` is outside `[0.0, 1.0]`.
    @discardableResult
    public func addDestinationTargeting(_ latitude: Double, _ longitude: Double, _ minConfidence: Double)
        throws -> DecisionRequestBuilder
    {
        try addDestinationTargeting(
            latitude: latitude, longitude: longitude, minConfidence: minConfidence
        )
    }

    public func clearLocationTargeting() -> DecisionRequestBuilder {
        if targeting != nil {
            targeting = Targeting(
                geo: targeting?.geo,
                location: nil,
                destination: targeting?.destination,
                custom: targeting?.custom,
                distance: targeting?.distance
            )
        }
        return self
    }

    public func clearDestinationTargeting() -> DecisionRequestBuilder {
        if targeting != nil {
            targeting = Targeting(
                geo: targeting?.geo,
                location: targeting?.location,
                destination: nil,
                custom: targeting?.custom,
                distance: targeting?.distance
            )
        }
        return self
    }

    /// Asks for the campaign's pins within `radius` metres of a point (Sponsored Pin Locations).
    ///
    /// This is a search the publisher is running, not a statement about where the viewer is —
    /// see ``Targeting/distance``. Rendering the pins that come back is the app's job; the SDK
    /// draws nothing and never infers that a pin was seen.
    ///
    /// - Parameter limit: narrows the campaign's own cap on how many points come back. It can
    ///   never widen it, and omitting it means "as many as the campaign allows".
    /// - Throws: ``SDKError/invalidDistanceCoordinate(latitude:longitude:)``,
    ///   ``SDKError/invalidDistanceRadius(_:)`` or ``SDKError/invalidDistanceLimit(_:)``.
    ///   The radius *ceiling* is server policy and is not checked here.
    @discardableResult
    public func setDistanceTargeting(
        latitude: Double,
        longitude: Double,
        radius: Double,
        limit: Int? = nil
    ) throws -> DecisionRequestBuilder {
        try Self.validateDistanceOrigin(latitude: latitude, longitude: longitude)
        guard radius > 0 else { throw SDKError.invalidDistanceRadius(radius) }
        try Self.validateDistanceLimit(limit)
        return applyDistance(
            Distance(
                latitude: latitude, longitude: longitude, radius: radius, bounds: nil, limit: limit
            )
        )
    }

    /// Asks for the campaign's pins inside a rectangle, measured from a point.
    ///
    /// The origin stays required: "nearest first" needs somewhere to measure from, and the
    /// centre of the rectangle is not necessarily where the viewer is.
    ///
    /// - Throws: ``SDKError/invalidDistanceCoordinate(latitude:longitude:)``,
    ///   ``SDKError/invalidDistanceBounds(_:)`` or ``SDKError/invalidDistanceLimit(_:)``.
    ///   The diagonal *ceiling* is server policy and is not checked here.
    @discardableResult
    public func setDistanceTargeting(
        latitude: Double,
        longitude: Double,
        bounds: DistanceBounds,
        limit: Int? = nil
    ) throws -> DecisionRequestBuilder {
        try Self.validateDistanceOrigin(latitude: latitude, longitude: longitude)
        try Self.validateDistanceBounds(bounds)
        try Self.validateDistanceLimit(limit)
        return applyDistance(
            Distance(
                latitude: latitude, longitude: longitude, radius: nil, bounds: bounds, limit: limit
            )
        )
    }

    /// Removes a previously set Sponsored Pin search, leaving every other targeting axis alone.
    @discardableResult
    public func clearDistanceTargeting() -> DecisionRequestBuilder {
        if targeting != nil {
            targeting = Targeting(
                geo: targeting?.geo,
                location: targeting?.location,
                destination: targeting?.destination,
                custom: targeting?.custom,
                distance: nil
            )
        }
        return self
    }

    private func applyDistance(_ distance: Distance) -> DecisionRequestBuilder {
        if targeting == nil {
            targeting = Targeting(distance: distance)
        } else {
            targeting = Targeting(
                geo: targeting?.geo,
                location: targeting?.location,
                destination: targeting?.destination,
                custom: targeting?.custom,
                distance: distance
            )
        }
        return self
    }

    private static func validateDistanceOrigin(latitude: Double, longitude: Double) throws {
        guard (-90.0 ... 90.0).contains(latitude), (-180.0 ... 180.0).contains(longitude) else {
            throw SDKError.invalidDistanceCoordinate(latitude: latitude, longitude: longitude)
        }
    }

    private static func validateDistanceBounds(_ b: DistanceBounds) throws {
        guard (-90.0 ... 90.0).contains(b.north), (-90.0 ... 90.0).contains(b.south),
              (-180.0 ... 180.0).contains(b.east), (-180.0 ... 180.0).contains(b.west)
        else {
            throw SDKError.invalidDistanceBounds(
                "latitudes must be in [-90, 90] and longitudes in [-180, 180]"
            )
        }
        guard b.north > b.south else {
            throw SDKError.invalidDistanceBounds("require north greater than south")
        }
        // The engine refuses a rectangle crossing the antimeridian, so west < east is flat.
        guard b.west < b.east else {
            throw SDKError.invalidDistanceBounds(
                "must not cross the antimeridian: west must be less than east"
            )
        }
    }

    private static func validateDistanceLimit(_ limit: Int?) throws {
        if let limit, limit <= 0 {
            throw SDKError.invalidDistanceLimit(limit)
        }
    }

    public func setCustomTargeting(_ custom: [Targeting.CustomKeyValue]?) -> DecisionRequestBuilder {
        let uniqueCustom = custom?.reduce(into: [Targeting.CustomKeyValue]()) { result, keyValue in
            result.removeAll { $0.key == keyValue.key }
            result.append(keyValue)
        }

        if targeting == nil {
            targeting = Targeting(custom: uniqueCustom)
        } else {
            targeting = Targeting(
                geo: targeting?.geo,
                location: targeting?.location,
                destination: targeting?.destination,
                custom: uniqueCustom,
                distance: targeting?.distance
            )
        }
        return self
    }

    public func addCustomTargeting(key: String, value: String) -> DecisionRequestBuilder {
        var currentCustom = targeting?.custom ?? []
        currentCustom.append((key: key, value: value))
        return setCustomTargeting(currentCustom)
    }

    public func addCustomTargeting<T: Numeric>(key: String, value: T) -> DecisionRequestBuilder {
        var currentCustom = targeting?.custom ?? []
        currentCustom.append((key: key, value: value))
        return setCustomTargeting(currentCustom)
    }

    public func addCustomTargeting(key: String, value: Bool) -> DecisionRequestBuilder {
        var currentCustom = targeting?.custom ?? []
        currentCustom.append((key: key, value: value))
        return setCustomTargeting(currentCustom)
    }

    public func clearCustomTargeting() -> DecisionRequestBuilder {
        if targeting != nil {
            targeting = Targeting(
                geo: targeting?.geo,
                location: targeting?.location,
                destination: targeting?.destination,
                custom: nil,
                distance: targeting?.distance
            )
        }
        return self
    }

    // MARK: - Audience signals

    /// Sets the `age_group` audience dimension; `nil` removes only that dimension. Last write wins,
    /// including against ``addCustomTargeting(key:value:)`` for the same key.
    @discardableResult
    public func setAgeGroup(_ value: AudienceSignals.AgeGroup?) -> DecisionRequestBuilder {
        setStandardSignal(key: .ageGroup, value: value?.rawValue)
    }

    /// Sets the `gender` audience dimension; `nil` removes only that dimension. Last write wins,
    /// including against ``addCustomTargeting(key:value:)`` for the same key.
    @discardableResult
    public func setGender(_ value: AudienceSignals.Gender?) -> DecisionRequestBuilder {
        setStandardSignal(key: .gender, value: value?.rawValue)
    }

    /// Sets the `account_type` audience dimension; `nil` removes only that dimension. Last write wins,
    /// including against ``addCustomTargeting(key:value:)`` for the same key.
    @discardableResult
    public func setAccountType(_ value: AudienceSignals.AccountType?) -> DecisionRequestBuilder {
        setStandardSignal(key: .accountType, value: value?.rawValue)
    }

    /// Sets the `subscription_status` audience dimension; `nil` removes only that dimension. Last write wins,
    /// including against ``addCustomTargeting(key:value:)`` for the same key.
    @discardableResult
    public func setSubscriptionStatus(_ value: AudienceSignals.SubscriptionStatus?) -> DecisionRequestBuilder {
        setStandardSignal(key: .subscriptionStatus, value: value?.rawValue)
    }

    /// Sets the `account_tenure` audience dimension; `nil` removes only that dimension. Last write wins,
    /// including against ``addCustomTargeting(key:value:)`` for the same key.
    @discardableResult
    public func setAccountTenure(_ value: AudienceSignals.AccountTenure?) -> DecisionRequestBuilder {
        setStandardSignal(key: .accountTenure, value: value?.rawValue)
    }

    /// Sets the `activity_frequency_30d` audience dimension; `nil` removes only that dimension. Last write wins,
    /// including against ``addCustomTargeting(key:value:)`` for the same key.
    @discardableResult
    public func setActivityFrequency30d(_ value: AudienceSignals.ActivityFrequency30d?) -> DecisionRequestBuilder {
        setStandardSignal(key: .activityFrequency30d, value: value?.rawValue)
    }

    /// Sets the `last_activity_recency` audience dimension; `nil` removes only that dimension. Last write wins,
    /// including against ``addCustomTargeting(key:value:)`` for the same key.
    @discardableResult
    public func setLastActivityRecency(_ value: AudienceSignals.LastActivityRecency?) -> DecisionRequestBuilder {
        setStandardSignal(key: .lastActivityRecency, value: value?.rawValue)
    }

    /// Sets the publisher segments as one canonical array; `nil` removes the entry. Last write wins.
    ///
    /// Syntax is checked locally: every code must match `^[a-zA-Z0-9_]+$` (no trimming, no case
    /// change; an empty string is invalid). Duplicates are dropped keeping first occurrence, the
    /// entry is always an array, and an empty list removes it. Registration is the engine's call:
    /// unknown codes are rejected server-side and archived codes are still accepted.
    ///
    /// - Throws: ``SDKError/invalidPublisherSegment(_:)`` on the first invalid code; the
    ///   builder is left completely unchanged.
    @discardableResult
    public func setPublisherSegments(_ codes: [String]?) throws -> DecisionRequestBuilder {
        guard let codes else {
            return setStandardSignal(key: .publisherSegments, value: nil)
        }
        for code in codes where !Self.isValidSegmentCode(code) {
            throw SDKError.invalidPublisherSegment(code)
        }
        var seen = Set<String>()
        let unique = codes.filter { seen.insert($0).inserted }
        let key = AudienceSignals.Key.publisherSegments
        if unique.isEmpty {
            return setStandardSignal(key: key, value: nil)
        }
        return setStandardSignal(key: key, value: unique)
    }

    private static func isValidSegmentCode(_ code: String) -> Bool {
        !code.isEmpty
            && code.unicodeScalars.allSatisfy {
                ($0.value >= 0x30 && $0.value <= 0x39) || ($0.value >= 0x41 && $0.value <= 0x5A)
                    || ($0.value >= 0x61 && $0.value <= 0x7A) || $0.value == 0x5F
            }
    }

    /// Replaces (or, with `nil`, removes) one standard signal's custom entry, leaving every
    /// other entry alone. When no custom entry remains, `custom` becomes `nil` so no empty
    /// array is ever sent.
    private func setStandardSignal(key: AudienceSignals.Key, value: Any?) -> DecisionRequestBuilder {
        var current = targeting?.custom ?? []
        current.removeAll { $0.key == key.rawValue }
        if let value {
            current.append((key: key.rawValue, value: value))
        }
        if targeting == nil, current.isEmpty {
            return self
        }
        return setCustomTargeting(current.isEmpty ? nil : current)
    }

    // User methods
    public func setUserId(_ id: String?) -> DecisionRequestBuilder {
        if user == nil {
            user = User(id: id)
        } else {
            user = User(
                id: id,
                ip: user?.ip,
                timezone: user?.timezone,
                consent: user?.consent
            )
        }
        return self
    }

    public func setUserIp(_ ip: String?) -> DecisionRequestBuilder {
        if user == nil {
            user = User(ip: ip)
        } else {
            user = User(
                id: user?.id,
                ip: ip,
                timezone: user?.timezone,
                consent: user?.consent
            )
        }
        return self
    }

    public func setUserTimezone(_ timezone: String?) -> DecisionRequestBuilder {
        if user == nil {
            user = User(timezone: timezone)
        } else {
            user = User(
                id: user?.id,
                ip: user?.ip,
                timezone: timezone,
                consent: user?.consent
            )
        }
        return self
    }

    public func setUserConsent(_ consent: User.Consent?) -> DecisionRequestBuilder {
        if user == nil {
            user = User(consent: consent)
        } else {
            user = User(
                id: user?.id,
                ip: user?.ip,
                timezone: user?.timezone,
                consent: consent
            )
        }
        return self
    }

    // MARK: - Journey Takeover Ads

    /// Sets the Journey `sessionId` for this request, overriding the sticky default seeded
    /// from the `AdMoai` instance. The value is forwarded verbatim (trimmed, blank omitted)
    /// at encode time. Emits a PII-safe warning if the value would be rejected by the engine.
    public func setSessionId(_ sessionId: String?) -> DecisionRequestBuilder {
        if let reason = DecisionRequest.journeySessionIdRejectionReason(sessionId) {
            logger?.warning("Journey sessionId will be ignored by the engine: \(reason, privacy: .public)")
        }
        // Store the wire form so `request.sessionId` matches exactly what is sent.
        self.sessionId = DecisionRequest.normalizedSessionId(sessionId)
        return self
    }

    public func clearSessionId() -> DecisionRequestBuilder {
        self.sessionId = nil
        return self
    }

    /// Sets the Journey opt state (`in`/`out`) for this request.
    public func setJourneyOpt(_ journeyOpt: JourneyOpt?) -> DecisionRequestBuilder {
        self.journeyOpt = journeyOpt
        return self
    }

    public func clearJourneyOpt() -> DecisionRequestBuilder {
        self.journeyOpt = nil
        return self
    }

    public func disableAppCollection() -> DecisionRequestBuilder {
        collectAppData = false
        app = nil
        return self
    }

    public func disableDeviceCollection() -> DecisionRequestBuilder {
        collectDeviceData = false
        device = nil
        return self
    }

    public func clearPlacements() -> DecisionRequestBuilder {
        placements.removeAll()
        return self
    }

    public func clearTargeting() -> DecisionRequestBuilder {
        targeting = nil
        return self
    }

    public func clearUser() -> DecisionRequestBuilder {
        user = nil
        return self
    }

    public func clearAll() -> DecisionRequestBuilder {
        _ = clearPlacements()
        _ = clearTargeting()
        _ = clearUser()
        _ = disableDeviceCollection()
        _ = disableAppCollection()
        // `journeyOpt` is a per-request control: a stale `optOut` carried into a reused
        // builder would change eligibility, so it is cleared here. The sticky `sessionId`
        // (seeded from the AdMoai instance) is intentionally preserved.
        _ = clearJourneyOpt()
        return self
    }

    /// The device object with the category read now: the category follows the platform state when
    /// each request is built, not when the builder (or the SDK) was created.
    private func deviceForBuild() -> Device? {
        guard let device else { return nil }
        return Device(
            id: device.id,
            model: device.model,
            manufacturer: device.manufacturer,
            os: device.os,
            osVersion: device.osVersion,
            timezone: device.timezone,
            language: device.language,
            carrier: device.carrier,
            category: deviceConfig.category
        )
    }

    // Build method
    public func build() -> DecisionRequest {
        // Misconfiguration guard: Journey context requires the Journey engine version.
        // Without apiVersion the engine ignores Journey (or, pre-deployment, rejects the
        // additive fields), so surface it rather than failing silently.
        if sessionId != nil || journeyOpt != nil, apiVersion == nil {
            logger?.warning(
                "Journey context (sessionId/journeyOpt) was set but SDKConfig.apiVersion is nil; the engine will not process Journey. Set apiVersion to the Journey engine version (e.g. \"2025-11-01\")."
            )
        }
        // Read the key names once, now; a value is never requested while building.
        let interactiveExperience = interactiveExperienceBox?.capability()
        if interactiveExperience != nil, (apiVersion ?? "") < "2025-11-01" {
            logger?.warning(
                "Interactive experiences are enabled but SDKConfig.apiVersion is older than 2025-11-01 or nil; Lead Generation, surveys and Save to Wallet are only served on 2025-11-01."
            )
        }
        return DecisionRequest(
            placements: placements,
            targeting: targeting,
            user: user,
            device: collectDeviceData ? deviceForBuild() : nil,
            app: collectAppData ? app : nil,
            sessionId: sessionId,
            journeyOpt: journeyOpt,
            interactiveExperience: interactiveExperience
        )
    }
}
