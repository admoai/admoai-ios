import Foundation
#if canImport(UIKit)
    import UIKit
#endif

// MARK: - Contact values the app can hold

/// The seven standard contact values a Lead Generation form can ask the app for. No other key exists.
///
/// The cases are the interactive experience contract's `prefillKeys`, in the contract's order.
public enum StandardAttributeKey: String, CaseIterable, Codable, Sendable {
    case firstName, lastName, fullName, email, phone, age, gender
}

/// Supplied by the app when it opts in.
///
/// The SDK reads `availableKeys` each time a request is built, so it must answer from memory,
/// without reading or fetching any value. Only key names leave the device.
///
/// ``value(for:)`` is called only after the viewer opened a form, only for the keys that form
/// requests and `availableKeys` holds. Values go to that form's page and nowhere else.
public protocol LeadFormValueProvider: AnyObject {
    var availableKeys: Set<StandardAttributeKey> { get }

    /// The value the app holds for `key`, or `nil` to leave that field empty.
    ///
    /// Answer from what the app already has: never fetch from a server just for this. The SDK waits
    /// 1.5 seconds in all for every key it asks about; a value that arrives later is discarded.
    /// A value is dropped when blank, longer than 256 characters, or, for `gender`, not one of
    /// `female`, `male`, `other`, `prefer_not_to_say`.
    func value(for key: StandardAttributeKey) async -> String?
}

public extension LeadFormValueProvider {
    /// Holds no values: every field stays empty.
    func value(for key: StandardAttributeKey) async -> String? {
        nil
    }
}

// MARK: - Opt-in state

/// Shared, mutable holder for the interactive-experience opt-in.
///
/// `AdMoai` is a struct, so an opt-in stored inline would fork across copies; the box makes every
/// copy share one opt-in, the way ``SessionBox`` shares the Journey session. It holds the provider
/// strongly; ``AdMoai/disableInteractiveExperiences()`` releases it.
///
/// It is also the one place that knows every live form controller (weakly) and how many hidden
/// forms are being prepared, so the bound on those and the disposal on a user or opt-in change
/// cover every copy of `AdMoai`. They are NOT process-wide across two separate `AdMoai(config:)`
/// values, which have separate boxes: an app has one.
internal final class InteractiveExperienceBox: @unchecked Sendable {
    private struct LiveController {
        weak var controller: LeadFormController?
        /// Recorded at registration, so a lead opt-out can spare surveys without the main actor.
        var isSurvey = false
    }

    private let lock = NSLock()
    private var provider: LeadFormValueProvider?
    /// The app declared that it shows surveys (Preference Collector). Independent of `provider`,
    /// which is the Lead Generation opt-in.
    private var preferenceCollectorDeclared = false
    /// The app declared that it shows Save to Wallet ads. No form, so no secure form view is needed.
    private var saveToWalletDeclared = false
    private var supportsSecureFormView: Bool
    private var currentGeneration = 0
    private var live: [LiveController] = []
    /// The form instances of the surveys this SDK instance opened (the page activated them). Once
    /// a survey is opened its session belongs to the engine, so a new controller on the same
    /// creative is not ended by the serve's deadline (PC-BR-164). Forgotten on a user change, and
    /// when surveys are withdrawn.
    private var openedSurveyInstances = Set<String>()
    /// At most `maxHiddenPreparedForms` forms prepared while never opened.
    let hiddenFormGate = HiddenFormGate()
    /// The app is in the background, as far as this box has heard (UIKit platforms only).
    private var appInBackground = false
    #if canImport(UIKit)
        private var lifecycleObservers: [NSObjectProtocol] = []
    #endif

    init() {
        // The secure form surface is a WKWebView hosted in UIKit: a platform without both (macOS,
        // Linux) cannot show the form, so it never declares support. No insecure fallback.
        #if canImport(WebKit) && canImport(UIKit)
            supportsSecureFormView = true
        #else
            supportsSecureFormView = false
        #endif
        observeAppLifecycle()
    }

    private func observeAppLifecycle() {
        #if canImport(UIKit)
            // Forms count foreground time only: their deadlines pause while the app is away.
            let center = NotificationCenter.default
            lifecycleObservers = [
                center.addObserver(
                    forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.appDidEnterBackground() }
                },
                center.addObserver(
                    forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.appWillEnterForeground() }
                },
            ]
        #endif
    }

    deinit {
        #if canImport(UIKit)
            lifecycleObservers.forEach { NotificationCenter.default.removeObserver($0) }
        #endif
    }

    /// Tells every live form the app went to the background.
    @MainActor
    func appDidEnterBackground() {
        lock.lock()
        appInBackground = true
        let controllers = live.compactMap(\.controller)
        lock.unlock()
        controllers.forEach { $0.appDidEnterBackground() }
    }

    /// Tells every live form the app is back.
    @MainActor
    func appWillEnterForeground() {
        lock.lock()
        appInBackground = false
        let controllers = live.compactMap(\.controller)
        lock.unlock()
        controllers.forEach { $0.appWillEnterForeground() }
    }

    /// Whether this platform can show the secure form view. Settable so tests can exercise the
    /// unsupported branch on a platform that has one.
    var platformSupportsSecureFormView: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return supportsSecureFormView
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            supportsSecureFormView = newValue
        }
    }

    /// Opts in with `newValue`, or out with `nil`. A different provider instance (or none) starts a
    /// new generation and disposes every live controller; the same instance changes nothing.
    ///
    /// The new provider, the new generation and the controllers to dispose are one transaction under
    /// the lock, so no reader sees the new provider with the old generation. Releasing the replaced
    /// provider and the main-actor disposal happen after it.
    func set(_ newValue: LeadFormValueProvider?) {
        lock.lock()
        let previous = provider
        guard previous !== newValue else {
            lock.unlock()
            return
        }
        provider = newValue
        // The lead opt-out (or a provider switch) ends lead forms only: surveys need no provider.
        let controllers = advanceGenerationLocked(keepingSurveys: true)
        lock.unlock()
        dispose(controllers)
        // The replaced provider is released only now: its deinit may call back into the SDK.
        withExtendedLifetime(previous) {}
    }

    /// The provider and the generation it belongs to, read together under the lock. A reader that
    /// needs both (a controller capturing its opt-in, a lookup starting) must use this, never two
    /// separate reads.
    func snapshot() -> (provider: LeadFormValueProvider?, generation: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (provider, currentGeneration)
    }

    /// The opt-in the lookups and forms created now belong to. Bumped by every change that makes
    /// an in-flight value lookup stale.
    var generation: Int {
        lock.lock()
        defer { lock.unlock() }
        return currentGeneration
    }

    /// Registers `controller`, which captured `generation` when it was created. When the opt-in or
    /// the user changed since, it is not registered and is disposed at once, so it never loads.
    /// A survey is judged against the declaration under the same lock: one withdrawn between the
    /// factory's check and this registration is disposed, never left live.
    @MainActor
    func register(_ controller: LeadFormController, generation: Int) {
        lock.lock()
        let surveyWithdrawn = controller.formType == .preferenceCollector && !preferenceCollectorDeclared
        guard generation == currentGeneration, !surveyWithdrawn else {
            lock.unlock()
            controller.dispose()
            return
        }
        live.removeAll { $0.controller == nil }
        live.append(LiveController(controller: controller, isSurvey: controller.formType == .preferenceCollector))
        let inBackground = appInBackground
        lock.unlock()
        if inBackground {
            controller.appDidEnterBackground()
        }
    }

    /// Records that the page activated the survey of `formInstanceId`, for a controller created in
    /// `generation`. An activation that arrives after a user change or a withdrawal of surveys,
    /// before the queued disposal ends its controller, records nothing: the reset stays a reset.
    func markSurveyOpened(_ formInstanceId: String, generation: Int) {
        lock.lock()
        defer { lock.unlock() }
        guard generation == currentGeneration, preferenceCollectorDeclared else { return }
        openedSurveyInstances.insert(formInstanceId)
    }

    /// Whether this SDK instance opened the survey of `formInstanceId` for the current user.
    func surveyWasOpened(_ formInstanceId: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return openedSurveyInstances.contains(formInstanceId)
    }

    /// The app switched or cleared its user: forms and lookups prepared for the old one end.
    func userDidChange() {
        lock.lock()
        let controllers = advanceGenerationLocked()
        lock.unlock()
        dispose(controllers)
    }

    /// Starts a new generation and takes the live controllers. The bump is immediate, so a lookup
    /// that completes before the disposal runs is already discarded. Call with the lock held.
    private func advanceGenerationLocked(keepingSurveys: Bool = false) -> [LeadFormController] {
        currentGeneration += 1
        if !keepingSurveys {
            openedSurveyInstances.removeAll()
        }
        let ending = keepingSurveys ? live.filter { !$0.isSurvey } : live
        live = keepingSurveys ? live.filter(\.isSurvey) : []
        return ending.compactMap(\.controller)
    }

    /// Disposes every live controller before it returns. Main actor only: the disposal itself is.
    @MainActor
    func userDidChangeNow() {
        lock.lock()
        let controllers = advanceGenerationLocked()
        lock.unlock()
        controllers.forEach { $0.dispose() }
    }

    /// Disposes on the main actor, outside the lock.
    private func dispose(_ controllers: [LeadFormController]) {
        guard !controllers.isEmpty else { return }
        Task { @MainActor in
            controllers.forEach { $0.dispose() }
        }
    }

    /// Opted in AND the platform has a secure form view.
    var isEnabled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return provider != nil && supportsSecureFormView
    }

    /// Declares, or withdraws, that the app shows surveys.
    ///
    /// Withdrawing it disposes every live survey; lead forms are untouched.
    func setPreferenceCollector(_ declared: Bool) {
        lock.lock()
        let withdrawn = preferenceCollectorDeclared && !declared
        preferenceCollectorDeclared = declared
        if withdrawn {
            openedSurveyInstances.removeAll()
        }
        let controllers = withdrawn ? live.compactMap(\.controller) : []
        lock.unlock()
        guard !controllers.isEmpty else { return }
        Task { @MainActor in
            controllers.filter { $0.formType == .preferenceCollector }.forEach { $0.dispose() }
        }
    }

    /// The app declared surveys AND the platform has a secure form view.
    var isPreferenceCollectorEnabled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return preferenceCollectorDeclared && supportsSecureFormView
    }

    /// The app declared Save to Wallet ads, on any platform.
    var isSaveToWalletEnabled: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return saveToWalletDeclared
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            saveToWalletDeclared = newValue
        }
    }

    /// Whether a form of `type` may be opened here: the app declared that type and the platform
    /// has a secure form view. An unknown type is never openable.
    func isEnabled(for type: FormExperienceType) -> Bool {
        switch type {
        case .leadGeneration: isEnabled
        case .preferenceCollector: isPreferenceCollectorEnabled
        default: false
        }
    }

    /// The capability to declare on a request, or nil when nothing must be declared. Reads the
    /// provider's key names once; never asks for a value.
    ///
    /// With only lead forms declared the object is exactly the Lead Generation one it has always been,
    /// with no `supportedTypes`, so an app that declared nothing newer sends what it sent before. Once
    /// the list is there it names every type, because the engine then reads nothing else.
    func capability() -> InteractiveExperienceCapability? {
        lock.lock()
        let lead = (supportsSecureFormView ? provider : nil)
        let surveys = supportsSecureFormView && preferenceCollectorDeclared
        let wallet = saveToWalletDeclared
        lock.unlock()
        var types: [FormExperienceType] = []
        if lead != nil {
            types.append(.leadGeneration)
        }
        if surveys {
            types.append(.preferenceCollector)
        }
        if wallet {
            types.append(.saveToWallet)
        }
        guard !types.isEmpty else { return nil }
        let keys = lead?.availableKeys ?? []
        return InteractiveExperienceCapability(
            supported: true,
            availableAttributeKeys: StandardAttributeKey.allCases.filter { keys.contains($0) },
            supportedTypes: types == [.leadGeneration] ? nil : types
        )
    }
}

// MARK: - Request side

/// The `interactiveExperience` request extension: the experiences beyond an ordinary ad that the app
/// shows, and which contact values (names only, never values) it holds.
public struct InteractiveExperienceCapability: Encodable, Equatable, Sendable {
    /// Always true when the extension is present.
    public let supported: Bool
    /// Deduplicated, in ``StandardAttributeKey`` declaration order. Empty when the app declared
    /// no lead forms: nothing else asks the app for values.
    public let availableAttributeKeys: [StandardAttributeKey]
    /// The experience types the app shows, present only when the app declared surveys
    /// (``AdMoai/enablePreferenceCollector()``) or Save to Wallet ads
    /// (``AdMoai/enableSaveToWallet()``): Lead Generation first when the app also opted in to lead
    /// forms, then Preference Collector, then Save to Wallet. `nil` (not sent) means lead forms
    /// only, the meaning every app had before the list existed.
    public let supportedTypes: [FormExperienceType]?

    init(
        supported: Bool,
        availableAttributeKeys: [StandardAttributeKey],
        supportedTypes: [FormExperienceType]? = nil
    ) {
        self.supported = supported
        self.availableAttributeKeys = availableAttributeKeys
        self.supportedTypes = supportedTypes
    }
}

// MARK: - Response side

/// The interactive experience a creative carries, when it carries one.
public enum InteractiveExperience: Equatable {
    case leadGeneration(LeadGenerationExperience)
    /// Present but unusable: unknown type (its string) or a malformed object (nil or the type).
    /// The app must not show this creative: there is nothing for a tap to open.
    case unsupported(type: String?)
}

/// A prepared Lead Generation form instance the viewer can open.
public struct LeadGenerationExperience: Equatable {
    public let formId: String
    public let preparedVersionId: String
    public let formInstanceId: String
    /// Never public: the form is opened by the SDK, not by the app. Not a secret, so it is printed.
    let launchUrl: URL
    public let expiresAt: Date
    public let prefillAttributeKeys: [StandardAttributeKey]
    /// Never public and never printed: it authorises opening this form instance.
    let preparationToken: String
    /// When `expiresAt` falls on the device's monotonic clock (nanoseconds, see ``MonotonicClock``),
    /// worked out when the descriptor was decoded from how long it had to live then, so a device
    /// clock that is wrong or changes while the form waits neither expires a good form nor keeps a
    /// lapsed one. `nil` for a descriptor not decoded from a response: `expiresAt` is then compared
    /// to the device's clock. Not part of the descriptor's identity.
    var deadlineMonotonicNs: UInt64?
    /// The pair of the ad answer that carried this form: the form's events carry it (BR-5). Not
    /// part of the descriptor's identity.
    var timingTag = DecisionTimingTag(nil)

    public static func == (lhs: LeadGenerationExperience, rhs: LeadGenerationExperience) -> Bool {
        lhs.formId == rhs.formId
            && lhs.preparedVersionId == rhs.preparedVersionId
            && lhs.formInstanceId == rhs.formInstanceId
            && lhs.launchUrl == rhs.launchUrl
            && lhs.expiresAt == rhs.expiresAt
            && lhs.prefillAttributeKeys == rhs.prefillAttributeKeys
            && lhs.preparationToken == rhs.preparationToken
    }

    /// The URL the SDK opens the form at, for scenario runners that assert it is well formed.
    /// Never call it in an app: the form is opened by the SDK, not by the app.
    @_spi(Testing)
    public var launchUrlForTesting: URL {
        launchUrl
    }
}

// MARK: - Monotonic time

/// A reading of the device's monotonic clock: it never goes back and is not moved by the user
/// changing the date or by time adjustments, and keeps counting while the device sleeps
/// (`CLOCK_MONOTONIC_RAW` on Apple platforms, `CLOCK_BOOTTIME` on Linux).
enum MonotonicClock {
    static func nowNs() -> UInt64 {
        #if canImport(Darwin)
            return clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
        #else
            var spec = timespec()
            clock_gettime(CLOCK_BOOTTIME, &spec)
            return UInt64(spec.tv_sec) * 1_000_000_000 + UInt64(spec.tv_nsec)
        #endif
    }
}

/// When a decision response arrived, on three clocks: the server's (its `Date` header, when it
/// sent one), the device's wall clock, and the device's monotonic one. A deadline the response
/// carries is how long after the response arrived it falls, so it can be placed on the monotonic
/// clock whatever the device's wall clock says.
struct ServerTimeAnchor: Equatable {
    static let userInfoKey = CodingUserInfoKey(rawValue: "com.admoai.serverTimeAnchor")!

    let serverDate: Date?
    let deviceDate: Date
    let monotonicNs: UInt64

    /// Anchors a response that arrived now. `dateHeader` is the response's HTTP `Date`.
    static func capture(dateHeader: String?, deviceDate: Date = Date(), monotonicNs: UInt64 = MonotonicClock.nowNs())
        -> ServerTimeAnchor
    {
        ServerTimeAnchor(
            serverDate: dateHeader.flatMap(parseHTTPDate),
            deviceDate: deviceDate,
            monotonicNs: monotonicNs
        )
    }

    /// Where `date` falls on the monotonic clock: the anchor plus the time from the response to
    /// `date`, measured on the server's clock when it gave one and on the device's otherwise.
    /// Never before the clock's zero.
    func monotonicNs(of date: Date) -> UInt64 {
        let seconds = date.timeIntervalSince(serverDate ?? deviceDate)
        let offset = seconds * 1_000_000_000
        guard offset > 0 else {
            let back = UInt64(min(-offset, Double(monotonicNs)))
            return monotonicNs - back
        }
        guard offset < Double(UInt64.max - monotonicNs) else { return UInt64.max }
        return monotonicNs + UInt64(offset)
    }

    /// RFC 1123, the form HTTP uses for `Date` (`Tue, 01 Dec 2026 10:00:00 GMT`).
    static func parseHTTPDate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: text.trimmingCharacters(in: .whitespaces))
    }
}

// MARK: - Redaction

extension LeadGenerationExperience: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "LeadGenerationExperience(formId: \(formId), preparedVersionId: \(preparedVersionId), "
            + "formInstanceId: \(formInstanceId), launchUrl: \(launchUrl), expiresAt: \(expiresAt), "
            + "prefillAttributeKeys: \(prefillAttributeKeys.map(\.rawValue)), preparationToken: <redacted>)"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: [
            "formId": formId,
            "preparedVersionId": preparedVersionId,
            "formInstanceId": formInstanceId,
            "launchUrl": launchUrl,
            "expiresAt": expiresAt,
            "prefillAttributeKeys": prefillAttributeKeys,
            "preparationToken": "<redacted>",
        ], displayStyle: .struct)
    }
}

extension InteractiveExperience: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        switch self {
        case let .leadGeneration(experience): "InteractiveExperience.leadGeneration(\(experience))"
        case let .unsupported(type): "InteractiveExperience.unsupported(type: \(type ?? "nil"))"
        }
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        switch self {
        case let .leadGeneration(experience):
            Mirror(self, children: ["leadGeneration": experience], displayStyle: .enum)
        case let .unsupported(type):
            Mirror(self, children: ["unsupported": type as Any], displayStyle: .enum)
        }
    }
}

// MARK: - Tolerant decoding

extension InteractiveExperience {
    static let leadGenerationType = "lead_generation"

    /// Total reader of a creative's `interactiveExperience` key: never throws. Absent or null is
    /// `nil`; anything present but unusable is ``unsupported(type:)``.
    ///
    /// - Parameter anchor: what time it was, on the server's clock and the device's monotonic one,
    ///   when the response arrived; the descriptor's deadline is placed on the monotonic clock from it.
    static func read<K: CodingKey>(
        from container: KeyedDecodingContainer<K>,
        forKey key: K,
        anchor: ServerTimeAnchor? = nil,
        timing: DecisionTiming? = nil
    ) -> InteractiveExperience? {
        guard container.contains(key), (try? container.decodeNil(forKey: key)) != true else { return nil }
        guard let wire = try? container.decode(Wire.self, forKey: key),
              let type = wire.type else { return .unsupported(type: nil) }
        guard type == leadGenerationType,
              let experience = wire.leadGeneration(anchor: anchor, timing: timing)
        else { return .unsupported(type: type) }
        return .leadGeneration(experience)
    }

    struct Wire: Decodable {
        private enum Keys: String, CodingKey {
            case type, formId, preparedVersionId, formInstanceId, launchUrl
            case preparationToken, expiresAt, prefillAttributeKeys
        }

        let type: String?
        let formId: String?
        let preparedVersionId: String?
        let formInstanceId: String?
        let launchUrl: String?
        let preparationToken: String?
        let expiresAt: String?
        let prefillAttributeKeys: [StandardAttributeKey]

        /// Throws only when the value is not an object.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            type = try? c.decode(String.self, forKey: .type)
            formId = try? c.decode(String.self, forKey: .formId)
            preparedVersionId = try? c.decode(String.self, forKey: .preparedVersionId)
            formInstanceId = try? c.decode(String.self, forKey: .formInstanceId)
            launchUrl = try? c.decode(String.self, forKey: .launchUrl)
            preparationToken = try? c.decode(String.self, forKey: .preparationToken)
            expiresAt = try? c.decode(String.self, forKey: .expiresAt)
            var seen = Set<StandardAttributeKey>()
            prefillAttributeKeys =
                ((try? c.decode([SafelyDecodable<String>].self, forKey: .prefillAttributeKeys)) ?? [])
                    .compactMap { $0.value.flatMap(StandardAttributeKey.init(rawValue:)) }
                    .filter { seen.insert($0).inserted }
        }

        func leadGeneration(anchor: ServerTimeAnchor?, timing: DecisionTiming?) -> LeadGenerationExperience? {
            guard let formId, !formId.isEmpty,
                  let preparedVersionId, !preparedVersionId.isEmpty,
                  let formInstanceId, !formInstanceId.isEmpty,
                  let preparationToken, !preparationToken.isEmpty,
                  let launchUrl, let url = URL(string: launchUrl),
                  url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty,
                  let expiresAt, let date = Wire.parseDate(expiresAt)
            else { return nil }
            return LeadGenerationExperience(
                formId: formId,
                preparedVersionId: preparedVersionId,
                formInstanceId: formInstanceId,
                launchUrl: url,
                expiresAt: date,
                prefillAttributeKeys: prefillAttributeKeys,
                preparationToken: preparationToken,
                deadlineMonotonicNs: anchor?.monotonicNs(of: date),
                timingTag: DecisionTimingTag(timing)
            )
        }

        private static func parseDate(_ string: String) -> Date? {
            let plain = ISO8601DateFormatter()
            plain.formatOptions = [.withInternetDateTime]
            if let date = plain.date(from: string) {
                return date
            }
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return fractional.date(from: string)
        }
    }
}

// MARK: - AdMoai opt-in

public extension AdMoai {
    /// Opts this app in to interactive experiences (Lead Generation forms).
    ///
    /// From now on every request this SDK builds declares that it can open one, and the names of
    /// the contact values `valueProvider.availableKeys` holds, never the values. Shared by every
    /// copy of this `AdMoai` value. The SDK holds `valueProvider` strongly until
    /// ``disableInteractiveExperiences()``.
    ///
    /// Lead Generation is served only on API version `2025-11-01`.
    func enableInteractiveExperiences(valueProvider: LeadFormValueProvider) {
        interactiveExperienceBox.set(valueProvider)
    }

    /// Opts out: requests stop declaring support and the provider is released.
    func disableInteractiveExperiences() {
        interactiveExperienceBox.set(nil)
    }

    /// Declares that this app shows surveys (Preference Collector forms).
    ///
    /// Upgrading the SDK alone never declares it: until this is called, no request says the app
    /// opens surveys and the app is never sent one. A survey needs no value provider and asks the
    /// app for no values. Independent of ``enableInteractiveExperiences(valueProvider:)``, which
    /// stays the Lead Generation opt-in: an app may declare either, or both, and is sent only the
    /// types it declared. Shared by every copy of this `AdMoai` value.
    ///
    /// Surveys are served only on API version `2025-11-01`.
    func enablePreferenceCollector() {
        interactiveExperienceBox.setPreferenceCollector(true)
    }

    /// Withdraws the survey declaration: requests stop listing surveys.
    func disablePreferenceCollector() {
        interactiveExperienceBox.setPreferenceCollector(false)
    }

    /// Whether this app declared surveys AND the platform has a secure form view.
    var preferenceCollectorEnabled: Bool {
        interactiveExperienceBox.isPreferenceCollectorEnabled
    }

    /// Ends every Lead Generation form this SDK has live, the way a user change does: every live
    /// form is disposed before it returns; each delegate hears ``LeadFormState/disposed``, its page
    /// is told and released, and a value lookup still in flight for it is dropped. Use it when the
    /// viewer signs out or the screens that hold the forms go away. It does not opt the app out:
    /// forms created afterwards work as usual.
    @MainActor
    func disposeAllLeadForms() {
        interactiveExperienceBox.userDidChangeNow()
    }

    /// Whether this app opted in AND the platform has a secure form view.
    var interactiveExperiencesEnabled: Bool {
        interactiveExperienceBox.isEnabled
    }

    /// For scenario runners on hosts without a secure form view (Linux, macOS CLI): declares what a
    /// capable device would. Never call it in an app.
    @_spi(Testing)
    func assumeSecureFormViewForTesting(_ value: Bool) {
        interactiveExperienceBox.platformSupportsSecureFormView = value
    }

    /// What this host's secure form view support currently is, so a runner can put it back.
    @_spi(Testing)
    var platformSupportsSecureFormViewForTesting: Bool {
        interactiveExperienceBox.platformSupportsSecureFormView
    }
}
