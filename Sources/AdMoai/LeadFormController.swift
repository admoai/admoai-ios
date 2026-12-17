import Foundation
#if canImport(OSLog)
    import OSLog
#endif

// MARK: - Public surface

/// Where the lead form is in its life. Carries only a state and, once submitted, the lead id and
/// when the form accepted it:
/// never the preparation token, a contact value, or an answer.
public enum LeadFormState: Equatable {
    case idle
    case preparing
    case prepared
    case activating
    case readyToShow
    case visible
    case submitting
    case submitted(leadId: String, submittedAt: Date)
    /// The form ended with `errorCode`. Decide whether to offer a retry from `retryable`, never from
    /// the code, and never show the code to the viewer. Codes the SDK itself reports:
    /// - `form_not_available`: Lead Generation is not available for this app right now (the form
    ///   page answered 404 or another 4xx, except 408 and 429). Not retryable: stop offering the
    ///   form on this ad.
    /// - `temporary_failure`: the form page could not be loaded (a 5xx server error, 429 rate
    ///   limited, 408 timeout, or no network), or it loaded and then did not answer in time (it
    ///   never said it was ready, never finished preparing or activating, or never applied the
    ///   prefill). Retryable: `retry()` loads it again.
    /// - `navigation_blocked`: the page tried to leave the form (a redirect, a reload, another
    ///   address), so the SDK closed it. Not retryable.
    /// - `renderer_gone`: the page's web content process ended. Retryable before activation.
    /// - `reloaded`: the page reloaded after activation and lost what the viewer typed.
    /// - `bridge_error`: the page and the SDK could not talk (an unsupported bridge version).
    ///
    /// Any other code is the one the form reported, from the contract's error codes.
    case failed(errorCode: String, retryable: Bool)
    case expired
    case disposed
}

/// Why the form asks the app to open a web address.
public enum LeadFormLinkPurpose: String, Equatable, Sendable {
    /// The form's privacy policy, available any time the form is shown.
    case privacyPolicy = "privacy_policy"
    /// The advertiser's website, offered only after the form was submitted.
    case websiteCta = "website_cta"
}

/// Receives the controller's state changes and the form's requests. Held weakly.
@MainActor
public protocol LeadFormControllerDelegate: AnyObject {
    func leadFormController(_ controller: LeadFormController, didChange state: LeadFormState)
    func leadFormControllerDidRequestClose(_ controller: LeadFormController)
    /// The form asks the app to open `url` (always `https`). Open it outside the form, for example
    /// in an `SFSafariViewController`: the form and the answers typed so far stay as they are.
    /// Do not add the form's identifiers or any value to it.
    ///
    /// Required: a form that cannot hand its links over cannot show the viewer the privacy policy,
    /// and the advertiser's website link would count as clicked without opening.
    func leadFormController(_ controller: LeadFormController, openExternalURL url: URL, purpose: LeadFormLinkPurpose)
}

// MARK: - Transport seam

/// Why the form page could not be loaded.
enum LeadFormLoadFailure: Equatable {
    /// The page answered a 4xx other than 408 and 429 (`404 form_not_available` while Lead
    /// Generation is off): loading it again cannot help.
    case unavailable
    /// No answer, a 5xx, 408 or 429: loading it again may work.
    case transient
    /// The surface refused a main-frame navigation before any page committed (the launch address
    /// redirected): there is no form, and nothing would ever answer.
    case blocked
    /// The web content process ended.
    case rendererLost
    /// The page committed and then tried to navigate the main frame somewhere else (a redirect, a
    /// reload, a form post): the surface cancelled it, and the form cannot be trusted to continue.
    case navigatedAway
}

/// What the controller needs from the surface that hosts the form page. Production is
/// ``SecureFormWebView``; unit tests drive the controller with a fake.
@MainActor
protocol LeadFormTransport: AnyObject {
    /// Receives each string the page posts, already filtered to the form's own frame and origin.
    var onMessage: ((String) -> Void)? { get set }
    /// The page could not be loaded, or its renderer was lost.
    var onLoadFailed: ((LeadFormLoadFailure) -> Void)? { get set }
    /// The main frame of the load the SDK started committed (its page is now the one on screen).
    /// Never called for the blank document a torn-down surface loads.
    var onCommit: (() -> Void)? { get set }
    func load(_ url: URL)
    func send(_ message: String)
    func teardown()
}

// MARK: - Clock seam

/// Something that can be called off.
@MainActor
protocol LeadFormCancellable: AnyObject {
    func cancel()
}

/// Runs an action once, after a delay, on the main actor. Production sleeps; tests advance a
/// manual one, so a deadline is judged without waiting for it.
@MainActor
protocol LeadFormScheduler: AnyObject {
    func schedule(afterMs: Int, _ action: @escaping @MainActor () -> Void) -> LeadFormCancellable
}

@MainActor
final class TaskLeadFormScheduler: LeadFormScheduler {
    private final class Handle: LeadFormCancellable {
        var task: Task<Void, Never>?

        func cancel() {
            task?.cancel()
        }
    }

    func schedule(afterMs: Int, _ action: @escaping @MainActor () -> Void) -> LeadFormCancellable {
        let handle = Handle()
        handle.task = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(afterMs, 0)) * 1_000_000)
            guard !Task.isCancelled else { return }
            action()
        }
        return handle
    }
}

// MARK: - Controller

/// Drives one Lead Generation form: prepares it in the background, activates it when the viewer
/// taps, and reports its state.
///
/// Create it with ``AdMoai/makeLeadFormController(for:presentation:)``. Call ``dispose()`` when the
/// form is no longer needed; releasing the controller also tears the page down, but without telling
/// it.
///
/// When the form is activated the controller asks the app's ``LeadFormValueProvider`` for the
/// values the form requests (it waits 1.5 seconds in all) and sends them to the form once. The
/// values are never logged, never passed to the delegate and not kept. Form events fire the
/// tracking URL the activation listed, once each; links the form requests reach the delegate.
///
/// At most two forms per app prepare in the background without having been opened: a further
/// ``prepare()`` waits (state stays `idle`) until one is opened, disposed or fails. ``open()``
/// never waits.
///
/// When the app disables interactive experiences, switches the provider, or changes the user id,
/// every live controller is disposed.
@MainActor
public final class LeadFormController {
    public weak var delegate: LeadFormControllerDelegate?
    public private(set) var state: LeadFormState = .idle
    public let presentation: LeadFormPresentation
    /// The form instance this controller drives (`formInstanceId` of the descriptor it was created
    /// for). Not a secret; use it to correlate your own logs.
    public var formInstanceId: String {
        experience.formInstanceId
    }

    /// Minted per controller; reaches the page only in the launch URL's fragment.
    let channel: String
    /// The platform container the app shows, created on demand (see `LeadFormView`).
    var surfaceHost: AnyObject?
    /// The modal host of the surface, created on demand and kept: one per controller.
    var modalHost: AnyObject?
    let transport: LeadFormTransport

    private let experience: FormExperience
    private let logger: Logger
    private let now: () -> Date
    private let monotonicNowNs: () -> UInt64
    /// When the latest load of the page started, until the page answered `prepared`.
    private var formLoadStartNs: UInt64?
    private let scheduler: LeadFormScheduler
    private let optIn: InteractiveExperienceBox
    private let generation: Int
    private let prefillTimeoutMs: Int
    private let tracking: LeadFormTracking

    private var exchanged = Set<String>()
    private var context = LeadFormBridge.Context()
    private var requestedKeys = Set<StandardAttributeKey>()
    private var activated = false
    private var bridgeReadySeen = false
    private var openRequested = false
    private var retryIsActivation = false
    private var retryIsReload = false
    /// A retry of a never-opened form that is waiting for a hidden-form slot.
    private var retryQueued = false
    private var surfaceVisible = false
    /// What the page was last told: it has heard `became_visible` and not yet `became_hidden`.
    private var pageThinksVisible = false
    private var hasBeenVisible = false
    private var prefillStarted = false
    private var isDisposed = false
    /// The handshake step the page is being waited on for, and its clock. Only one runs at a time.
    private var handshake: (deadline: LeadFormBridge.HandshakeDeadline, clock: PausableClock)?
    /// The app is in the background: foreground-only clocks are paused.
    private var appInBackground = false
    /// A survey's step URLs and what was fired; `nil` for a lead form, which never fires steps.
    private let stepEvents: FormStepEvents?
    /// A survey this SDK instance already opened (a new controller on the same creative after
    /// `dispose()`): its session belongs to the engine, which judges it and answers through the page,
    /// so the serve's deadline never ends it here and no local expiry runs (PC-BR-164, PC-BR-166).
    private let reopensOpenedSurvey: Bool
    /// A survey's preparation deadline, counted in the foreground; `nil` for a lead form.
    private var expiryClock: PausableClock?
    /// A retry that reloads the page started, and its new main frame has not committed yet: whatever
    /// the old page still says is ignored.
    private var awaitingCommit = false
    private var loggedSilencedMessage = false
    /// A `website_cta` link was handed to the delegate: only then can its click count.
    private var websiteLinkHandedOver = false
    /// The page reported the website click before handing the link over (the contract allows either
    /// order): it is counted when the link reaches the app, and never if it does not.
    private var websiteClickWaitingForLink = false

    /// The kind of form this controller drives: a Lead Generation form or a survey.
    public var formType: FormExperienceType {
        experience.type
    }

    convenience init(
        experience: LeadGenerationExperience,
        presentation: LeadFormPresentation,
        transport: LeadFormTransport,
        logger: Logger,
        now: @escaping () -> Date = Date.init,
        monotonicNowNs: @escaping () -> UInt64 = MonotonicClock.nowNs,
        scheduler: LeadFormScheduler? = nil,
        optIn: InteractiveExperienceBox = InteractiveExperienceBox(),
        prefillTimeoutMs: Int = LeadFormBridge.Limits.prefillLookupTimeoutMs,
        fireTracking: @escaping LeadFormTracking.Send = { _, done in done(true) },
        retryDelaysMs: [Int] = LeadFormTracking.defaultRetryDelaysMs
    ) {
        self.init(
            form: FormExperience(lead: experience),
            presentation: presentation,
            transport: transport,
            logger: logger,
            now: now,
            monotonicNowNs: monotonicNowNs,
            scheduler: scheduler,
            optIn: optIn,
            prefillTimeoutMs: prefillTimeoutMs,
            fireTracking: fireTracking,
            retryDelaysMs: retryDelaysMs
        )
    }

    init(
        form experience: FormExperience,
        presentation: LeadFormPresentation,
        transport: LeadFormTransport,
        logger: Logger,
        now: @escaping () -> Date = Date.init,
        monotonicNowNs: @escaping () -> UInt64 = MonotonicClock.nowNs,
        scheduler: LeadFormScheduler? = nil,
        optIn: InteractiveExperienceBox = InteractiveExperienceBox(),
        prefillTimeoutMs: Int = LeadFormBridge.Limits.prefillLookupTimeoutMs,
        fireTracking: @escaping LeadFormTracking.Send = { _, done in done(true) },
        retryDelaysMs: [Int] = LeadFormTracking.defaultRetryDelaysMs
    ) {
        self.experience = experience
        self.presentation = presentation
        self.transport = transport
        self.logger = logger
        self.now = now
        self.monotonicNowNs = monotonicNowNs
        self.scheduler = scheduler ?? TaskLeadFormScheduler()
        self.optIn = optIn
        self.prefillTimeoutMs = prefillTimeoutMs
        generation = optIn.snapshot().generation
        stepEvents = experience.type == .preferenceCollector ? FormStepEvents() : nil
        reopensOpenedSurvey = experience.type == .preferenceCollector
            && optIn.surveyWasOpened(experience.formInstanceId)
        tracking = LeadFormTracking(
            send: fireTracking,
            timing: experience.timingTag.timing,
            retryDelaysMs: retryDelaysMs,
            logger: logger
        )
        channel = Self.mintChannel()
        transport.onMessage = { [weak self] text in self?.receive(text) }
        transport.onLoadFailed = { [weak self] in self?.loadFailed($0) }
        transport.onCommit = { [weak self] in self?.pageCommitted() }
        optIn.register(self, generation: generation)
        startExpiryIfSurvey()
    }

    deinit {
        // Dropping the controller must not leave a page running. `teardown` is main-actor work and
        // a deinit is not, so it is handed over; the gate learns the slot is free the same way.
        let transport = transport
        let gate = optIn.hiddenFormGate
        Task { @MainActor in
            transport.onMessage = nil
            transport.onLoadFailed = nil
            transport.onCommit = nil
            transport.teardown()
            gate.slotMayHaveFreed()
        }
    }

    // MARK: Commands

    /// Starts preparing the form in the background. Harmless when already started.
    ///
    /// Preparing in the background is bounded: when two other forms are already preparing or
    /// prepared without having been opened, this one stays `idle` and starts when one of them is
    /// opened, disposed or fails.
    public func prepare() {
        guard !isDisposed, state == .idle, !expireIfPastDeadline() else { return }
        if optIn.hiddenFormGate.acquire(self) {
            startPreparing()
        }
    }

    /// The gate has a slot for this form after it waited.
    func startQueuedPrepare() {
        if retryQueued {
            retryQueued = false
            guard !isDisposed, case .failed(_, retryable: true) = state else {
                optIn.hiddenFormGate.release(self)
                return
            }
            guard !expireIfPastDeadline() else { return }
            performRetry()
            return
        }
        guard !isDisposed, state == .idle else {
            // A form the page brought back to `prepared` while it waited for a slot now holds one.
            if !isDisposed, !openRequested, state == .prepared {
                return
            }
            optIn.hiddenFormGate.release(self)
            return
        }
        guard !expireIfPastDeadline() else { return }
        startPreparing()
    }

    private func startPreparing() {
        set(.preparing)
        loadPage()
    }

    /// Loads the launch address and waits for the page's `bridge_ready`.
    private func loadPage() {
        // The form load time (BR-5b) runs from the latest load of the page to its `prepared`.
        formLoadStartNs = monotonicNowNs()
        tracking.formLoadStarted()
        if let deadline = LeadFormBridge.Limits.handshakeDeadlines.first(where: { $0.startsWhen == .load }) {
            startClock(deadline)
        }
        transport.load(launchURL())
    }

    /// The viewer tapped: activates the form, preparing it first when that has not happened yet
    /// (the same load is reused, never a second one).
    public func open() {
        guard !isDisposed else { return }
        // After the tap, only open() judges the deadline, as for a lead form: a survey's own
        // expiry runs only while it waits untapped.
        cancelExpiry()
        // Opening is not hidden prewarm: the form stops counting against the bound, or leaves its queue.
        optIn.hiddenFormGate.release(self)
        switch state {
        case .idle:
            openRequested = true
            guard !expireIfPastDeadline() else { return }
            startPreparing()
        case .preparing:
            openRequested = true
            expireIfPastDeadline()
        case .prepared:
            openRequested = true
            // A survey tapped at its deadline expires instead of activating, so the app, which
            // calls open() before firing the click, fires none. Lead forms keep their behaviour.
            if experience.type == .preferenceCollector, expireIfPastDeadline() {
                return
            }
            sendActivate()
        case .failed(_, retryable: true):
            // The viewer tapped a form that failed in the background (or whose retry was waiting for
            // a slot): an opened form needs no slot, and it retries now rather than at the app's
            // next `retry()`, so the tap is not lost.
            retryQueued = false
            openRequested = true
            performRetry()
        default:
            break
        }
    }

    /// Tries again after a failure the form said is retryable.
    ///
    /// A form that was never opened is hidden prewarm like any other: when two other forms hold the
    /// hidden-form slots, the retry waits (the state stays `failed`) and proceeds when one frees.
    /// An opened form retries at once.
    public func retry() {
        guard !isDisposed, case .failed(_, retryable: true) = state else { return }
        if !openRequested, !optIn.hiddenFormGate.acquire(self) {
            retryQueued = true
            return
        }
        performRetry()
    }

    private func performRetry() {
        // Every retry path, a tap's included, hands the page the token again: never past the deadline.
        guard !expireIfPastDeadline() else { return }
        if retryIsReload {
            // No page was listening: load it again; its bridge_ready starts the exchange. Everything
            // tied to the old page goes, so the new one establishes its own readiness.
            retryIsReload = false
            resetPageScopedState()
            awaitingCommit = true
            loggedSilencedMessage = false
            set(.preparing)
            loadPage()
        } else if retryIsActivation {
            retryIsActivation = false
            sendActivate()
        } else {
            set(.preparing)
            send(.retryPrepare)
        }
    }

    private func resetPageScopedState() {
        bridgeReadySeen = false
        exchanged = []
        context = LeadFormBridge.Context()
        requestedKeys = []
        activated = false
        prefillStarted = false
        retryIsActivation = false
        pageThinksVisible = false
        stepEvents?.activatedAgain()
    }

    /// The main frame of the load the SDK started committed: the old page is gone.
    private func pageCommitted() {
        awaitingCommit = false
    }

    /// Whether the descriptor's authorization has lapsed. The deadline is read off a monotonic
    /// clock when the descriptor was decoded with one, so the device's clock (set wrong, or changed
    /// while the form waited) neither expires a good form nor keeps a lapsed one alive; a descriptor
    /// built without one is judged by its `expiresAt` against the clock.
    ///
    /// A survey this SDK already opened is never past it: the engine's clock is the only one.
    private func isPastDeadline() -> Bool {
        if reopensOpenedSurvey {
            return false
        }
        if let deadline = experience.deadlineMonotonicNs {
            return monotonicNowNs() >= deadline
        }
        return now() >= experience.expiresAt
    }

    /// Moves to `expired` when the descriptor's deadline has passed. Nothing is sent, and the
    /// surface goes: the page holds the preparation token.
    @discardableResult
    private func expireIfPastDeadline() -> Bool {
        guard isPastDeadline() else { return false }
        set(.expired)
        tearDownTransport()
        return true
    }

    private func tearDownTransport() {
        transport.onMessage = nil
        transport.onLoadFailed = nil
        transport.onCommit = nil
        transport.teardown()
    }

    // MARK: Clocks

    /// A deadline that counts foreground time only: it stops when the app goes to the background and
    /// resumes with the time that was left. The time left is worked out on the monotonic clock.
    private struct PausableClock {
        var timer: LeadFormCancellable?
        var remainingMs: Int
        var startedNs: UInt64
        let fire: @MainActor () -> Void
    }

    private func startPausable(timeoutMs: Int, fire: @escaping @MainActor () -> Void) -> PausableClock {
        var clock = PausableClock(timer: nil, remainingMs: timeoutMs, startedNs: monotonicNowNs(), fire: fire)
        if !appInBackground {
            clock.timer = scheduler.schedule(afterMs: timeoutMs, fire)
        }
        return clock
    }

    private func pause(_ clock: inout PausableClock) {
        guard let timer = clock.timer else { return }
        timer.cancel()
        let elapsedMs = Int(min(monotonicNowNs() &- clock.startedNs, UInt64(Int.max)) / 1_000_000)
        clock.remainingMs = max(clock.remainingMs - elapsedMs, 0)
        clock.timer = nil
    }

    private func resume(_ clock: inout PausableClock) {
        guard clock.timer == nil else { return }
        clock.startedNs = monotonicNowNs()
        clock.timer = scheduler.schedule(afterMs: clock.remainingMs, clock.fire)
    }

    /// The app went to the background: the handshake clock stops where they are. The
    /// descriptor's expiry does not pause.
    func appDidEnterBackground() {
        guard !isDisposed, !appInBackground else { return }
        appInBackground = true
        if var running = handshake {
            pause(&running.clock)
            handshake = running
        }
        pauseExpiry()
    }

    /// The app is back: the clocks run again with the time they had left.
    func appWillEnterForeground() {
        guard !isDisposed, appInBackground else { return }
        appInBackground = false
        if var running = handshake {
            resume(&running.clock)
            handshake = running
        }
        resumeExpiry()
    }

    /// Starts the clock for `step`, replacing any other: the handshake waits on one answer at a time.
    private func startClock(_ deadline: LeadFormBridge.HandshakeDeadline) {
        handshake?.clock.timer?.cancel()
        let clock = startPausable(timeoutMs: deadline.timeoutMs) { [weak self] in
            self?.handshakeExpired(deadline)
        }
        handshake = (deadline, clock)
    }

    // MARK: Survey expiry

    /// A survey not activated by the descriptor's deadline moves itself to `expired`, so no tap is
    /// billed on a form that can no longer open. The deadline is real time (the preparation token
    /// expires on the server whatever the app does): the timer sleeps with the app, and coming back
    /// judges the deadline at once. A lead form never schedules this: the app's `open` expires it.
    private func startExpiryIfSurvey() {
        guard experience.type == .preferenceCollector, !reopensOpenedSurvey else { return }
        let remainingMs: Int
        if let deadline = experience.deadlineMonotonicNs {
            // One clock read for the comparison and the subtraction, so an overdue deadline is
            // zero and never underflows; rounded up, so the timer never fires before the deadline.
            let nowNs = monotonicNowNs()
            let leftNs = deadline > nowNs ? deadline - nowNs : 0
            remainingMs = Int(min(leftNs / 1_000_000 + (leftNs % 1_000_000 == 0 ? 0 : 1), UInt64(Int.max / 2)))
        } else {
            let leftMs = (experience.expiresAt.timeIntervalSince(now()) * 1000).rounded(.up)
            remainingMs = max(Int(min(leftMs, Double(Int.max / 2))), 0)
        }
        expiryClock = startPausable(timeoutMs: remainingMs) { [weak self] in
            self?.surveyDeadlinePassed()
        }
    }

    private func surveyDeadlinePassed() {
        expiryClock = nil
        guard !isDisposed, !activated, !isFinished else { return }
        // A timer that woke early (scheduler granularity) waits for the rest; it never gives up.
        if !expireIfPastDeadline() {
            startExpiryIfSurvey()
        }
    }

    private func pauseExpiry() {
        guard var clock = expiryClock else { return }
        pause(&clock)
        expiryClock = clock
    }

    /// Back in the foreground: a deadline that passed while the app was away expires the survey
    /// now; otherwise the timer restarts on the time really left.
    private func resumeExpiry() {
        guard expiryClock != nil else { return }
        cancelExpiry()
        guard !isDisposed, !activated, !isFinished, !expireIfPastDeadline() else { return }
        startExpiryIfSurvey()
    }

    private func cancelExpiry() {
        expiryClock?.timer?.cancel()
        expiryClock = nil
    }

    /// Stops the running clock when the page's answer `wireType` is one that ends it.
    private func stopClock(onAnswer wireType: String) {
        guard let current = handshake, current.deadline.endsOn.contains(wireType) else { return }
        current.clock.timer?.cancel()
        handshake = nil
    }

    private func stopClocks() {
        handshake?.clock.timer?.cancel()
        handshake = nil
    }

    /// The page did not answer in time: the form failed, and `retry()` loads the page again.
    private func handshakeExpired(_ deadline: LeadFormBridge.HandshakeDeadline) {
        guard !isDisposed, !isFinished, handshake?.deadline == deadline else { return }
        handshake = nil
        logger.warning("Lead form page missed the \(deadline.key, privacy: .public) deadline")
        retryIsReload = true
        retryIsActivation = false
        set(.failed(
            errorCode: LeadFormBridge.Limits.handshakeTimeoutErrorCode,
            retryable: LeadFormBridge.Limits.handshakeOutcomeRetryable
        ))
    }

    /// Hands the viewer's back press to the form. While the form is on screen (shown, submitting,
    /// or on its confirmation) the page does what its own Back arrow does: it goes back one stage
    /// with the answers kept, or asks to close on its first stage and on the confirmation, which
    /// reaches the delegate as a close request. While submitting the press is consumed and nothing
    /// is sent, since the page would ignore it.
    ///
    /// iOS has no system back button; call it from your own back control or gesture when you have
    /// one. It never closes the form by itself.
    ///
    /// - Returns: `true` when the form consumed the press; `false` when it belongs to the app (the
    ///   form is not on screen, has not been shown yet, failed, expired or was disposed, or the
    ///   message could not be sent).
    public func handleBack() -> Bool {
        guard !isDisposed, surfaceVisible, hasBeenVisible else { return false }
        switch state {
        case .submitting:
            return true
        case .visible, .submitted:
            return send(.back)
        default:
            return false
        }
    }

    /// Ends the form: tells the page when it is listening, releases the surface. Idempotent; after
    /// it every call and every incoming message is ignored and the delegate hears nothing more.
    public func dispose() {
        guard !isDisposed else { return }
        if bridgeReadySeen,
           let text = try? AppMessage.dispose.encode(
               instanceId: experience.formInstanceId,
               channel: channel,
               exchanged: exchanged
           )
        {
            transport.send(text)
        }
        isDisposed = true
        cancelExpiry()
        stopClocks()
        tearDownTransport()
        state = .disposed
        optIn.hiddenFormGate.release(self)
        delegate?.leadFormController(self, didChange: .disposed)
    }

    // MARK: Surface visibility (called by the container)

    func surfaceDidBecomeVisible() {
        guard !isDisposed else { return }
        surfaceVisible = true
        switch state {
        case .readyToShow:
            showIfReady()
        case .submitting:
            // The page keeps its state while submitting; it only needs to hear the change.
            guard hasBeenVisible, !pageThinksVisible else { return }
            pageThinksVisible = true
            send(.becameVisible)
        default:
            break
        }
    }

    func surfaceDidBecomeHidden() {
        guard !isDisposed else { return }
        surfaceVisible = false
        if state == .visible {
            set(.readyToShow)
        }
        guard pageThinksVisible, !isFinished else { return }
        pageThinksVisible = false
        send(.becameHidden)
    }

    /// The page hears `became_visible` first, then the delegate hears `visible`: a delegate that
    /// hides the surface from that callback produces a `became_hidden` the page can accept.
    private func showIfReady() {
        guard state == .readyToShow else { return }
        hasBeenVisible = true
        pageThinksVisible = true
        send(.becameVisible)
        guard state == .readyToShow else { return }
        set(.visible)
    }

    // MARK: Incoming

    private func receive(_ text: String) {
        guard !isDisposed else { return }
        guard !awaitingCommit else {
            // A reload retry is loading: this is the old page, which must not steer the new one.
            if !loggedSilencedMessage {
                loggedSilencedMessage = true
                logger.debug("Lead form ignores messages until the reloaded page commits")
            }
            return
        }
        let result = LeadFormBridge.validateIncoming(
            text,
            expected: experience.formInstanceId,
            channel: channel,
            exchanged: exchanged,
            context: context
        )
        switch result {
        case let .failure(rejection):
            logger.warning("Lead form bridge refused a message: \(rejection.description, privacy: .public)")
            // A page that speaks a bridge version this SDK does not, or whose first word is not a
            // valid `bridge_ready`: it can never complete the handshake, and the form is unavailable.
            // Nothing was sent, so the token never left.
            // The same goes for a refused message of the type the running clock waits for: nothing
            // else will answer it, so waiting out the clock would only invite a retry that meets
            // the same refusal.
            if rejection.isUnsupportedBridgeVersion || refusedFirstBridgeReady(text) || refusedAwaitedMessage(text),
               !isFinished
            {
                set(.failed(errorCode: "bridge_error", retryable: false))
            }
        case let .success(message):
            exchanged.insert(message.wireType)
            handle(message)
            // Each answer closes one `submitting`: a second answer, or one after a failure with no
            // new `submitting`, is refused as out of order.
            switch message {
            case .submitted, .submitFailed: exchanged.remove("submitting")
            default: break
            }
        }
    }

    /// Whether `text` claims to be a `bridge_ready` and the page has not been ready yet. Only the
    /// message's type is read; nothing of it is logged.
    private func refusedFirstBridgeReady(_ text: String) -> Bool {
        guard !bridgeReadySeen, case let .success(envelope) = BridgeEnvelope.decode(text) else { return false }
        return envelope.type == "bridge_ready"
    }

    /// Whether `text` claims to be the answer the running handshake clock waits for. Only the
    /// message's type is read; nothing of it is logged.
    private func refusedAwaitedMessage(_ text: String) -> Bool {
        guard let awaited = handshake?.deadline.endsOn,
              case let .success(envelope) = BridgeEnvelope.decode(text) else { return false }
        return awaited.contains(envelope.type)
    }

    /// The page failed to load, was blocked, or lost its renderer. Only the entry page counts: once
    /// the bridge is up, a load error is not the form failing to load. A lost renderer after
    /// activation is final (the answers typed so far are gone); before, loading again is safe.
    private func loadFailed(_ failure: LeadFormLoadFailure) {
        guard !isDisposed, !isFinished else { return }
        if failure == .navigatedAway {
            // The page left the form after it committed: whatever is on screen is no longer the form.
            set(.failed(errorCode: "navigation_blocked", retryable: false))
            tearDownTransport()
            return
        }
        if failure == .rendererLost {
            if case .failed(_, retryable: true) = state {
                // A retryable failure from the page: its renderer is gone too, so retry must reload.
                retryIsReload = true
            } else if activated {
                set(.failed(errorCode: "renderer_gone", retryable: false))
            } else if [.preparing, .prepared, .activating].contains(state) {
                retryIsReload = true
                set(.failed(errorCode: "renderer_gone", retryable: true))
            }
            return
        }
        guard !bridgeReadySeen, [.preparing, .prepared, .activating].contains(state) else { return }
        switch failure {
        case .unavailable:
            // The page answered a 4xx (404 form_not_available) and will never send bridge_ready.
            set(.failed(errorCode: "form_not_available", retryable: false))
        case .blocked:
            set(.failed(errorCode: "navigation_blocked", retryable: false))
        case .transient, .rendererLost, .navigatedAway:
            retryIsReload = true
            set(.failed(errorCode: "temporary_failure", retryable: true))
        }
    }

    private var isFinished: Bool {
        switch state {
        case .failed(_, retryable: false), .expired, .disposed, .submitted: true
        default: false
        }
    }

    private func handle(_ message: RuntimeMessage) {
        switch message {
        case .bridgeReady:
            handleBridgeReady()
        case .prepared:
            if case .failed(_, retryable: true) = state {
                // The page recovered by itself (its own "Try again"): carry on from where it is. A
                // form never opened is hidden prewarm again, so it takes a hidden slot (it waits in
                // the queue when none is free).
                resumeAfterPageRecovered()
                if !openRequested {
                    _ = optIn.hiddenFormGate.acquire(self)
                }
            } else {
                guard state == .preparing else { return }
            }
            stopClock(onAnswer: "prepared")
            if let start = formLoadStartNs {
                formLoadStartNs = nil
                tracking.formLoaded(ms: DecisionTiming.wholeMilliseconds(from: start, to: monotonicNowNs()))
            }
            set(.prepared)
            // The delegate may itself have opened the form from the callback.
            if openRequested, state == .prepared {
                // A survey tapped while preparing (or reloaded) is judged again: past its deadline it
                // expires instead of activating.
                if experience.type == .preferenceCollector, expireIfPastDeadline() {
                    return
                }
                sendActivate()
            }
        case let .activated(_, keys, events):
            guard experience.type == .leadGeneration else {
                pageIsOfAnotherType()
                return
            }
            if case .failed(_, retryable: true) = state, !activated {
                resumeAfterPageRecovered()
                set(.activating)
            }
            guard state == .activating, !activated else { return }
            stopClock(onAnswer: "activated")
            activated = true
            requestedKeys = Set(keys)
            context.activatedEvents = Set(events.keys)
            tracking.activated(events: events)
            startPrefill()
        case .prefillApplied:
            guard state == .activating, activated else { return }
            stopClock(onAnswer: "prefill_applied")
            set(.readyToShow)
            if surfaceVisible {
                showIfReady()
            }
        case let .prepareFailed(code, retryable):
            guard state == .preparing || state == .activating else { return }
            stopClock(onAnswer: "prepare_failed")
            if code == .expired {
                set(.expired)
                return
            }
            retryIsActivation = state == .activating
            // `error-codes.json` decides which codes can ever be retried; the form can only narrow it.
            set(.failed(errorCode: code.rawValue, retryable: retryable && code.isRetryable && !activated))
        case let .fatalError(code):
            guard !isFinished else { return }
            set(code == .expired ? .expired : .failed(errorCode: code.rawValue, retryable: false))
        case .requestClose:
            delegate?.leadFormControllerDidRequestClose(self)
        case let .requestExternalURL(purpose, url):
            guard let delegate else {
                logger.warning("Lead form link not handed over: the app has no delegate")
                return
            }
            if purpose == .websiteCta {
                websiteLinkHandedOver = true
            }
            delegate.leadFormController(self, openExternalURL: url, purpose: purpose)
            // Counted now when the page already reported it, or when the app disposed the form inside
            // the callback: the page's report would then arrive at a disposed controller and be lost.
            if purpose == .websiteCta, websiteClickWaitingForLink || isDisposed {
                websiteClickWaitingForLink = false
                tracking.event(.websiteCtaClick)
            }
        case let .event(name):
            // The advertiser is billed for a website click the viewer could make: one whose link
            // this controller never handed to the app did not happen.
            if name == .websiteCtaClick, !websiteLinkHandedOver {
                // Counted when its link reaches the app; dropped if it never does.
                websiteClickWaitingForLink = true
                return
            }
            tracking.event(name)
        case .submitting:
            guard hasBeenVisible, state == .visible || state == .readyToShow else { return }
            set(.submitting)
        case .submitFailed:
            guard state == .submitting else { return }
            set(surfaceVisible ? .visible : .readyToShow)
        case let .submitted(leadId, submittedAt):
            guard experience.type == .leadGeneration else {
                pageIsOfAnotherType()
                return
            }
            guard state == .submitting else { return }
            set(.submitted(leadId: leadId, submittedAt: submittedAt))
        case let .surveyActivated(_, events):
            guard experience.type == .preferenceCollector else {
                pageIsOfAnotherType()
                return
            }
            if case .failed(_, retryable: true) = state, !activated {
                resumeAfterPageRecovered()
                set(.activating)
            }
            guard state == .activating, !activated else { return }
            stopClock(onAnswer: "activated")
            activated = true
            context.activatedEvents = Set(events.keys)
            tracking.activated(events: events)
            stepEvents?.activatedAgain()
            cancelExpiry()
            optIn.markSurveyOpened(experience.formInstanceId, generation: generation)
            // A survey asks the app for no values: no prefill is exchanged and it is ready at once.
            set(.readyToShow)
            if surfaceVisible {
                showIfReady()
            }
        case let .surveySubmitted(responseId, submittedAt):
            guard experience.type == .preferenceCollector else {
                pageIsOfAnotherType()
                return
            }
            guard state == .submitting else { return }
            set(.submitted(leadId: responseId, submittedAt: submittedAt))
        case let .stepEvent(stepId, url):
            stepEvents?.stepEvent(stepId: stepId, url: url)
        case let .stageReached(stepId):
            if let url = stepEvents?.reached(stepId: stepId) {
                tracking.fire(url: url, label: LeadFormBridge.Limits.stageReachName)
            }
        }
    }

    /// The page answered as a form of another type than the descriptor this controller was made
    /// for: it is not the form the viewer tapped, so it is never shown.
    private func pageIsOfAnotherType() {
        logger.warning("Form closed: the page is not of the type its descriptor names")
        guard !isFinished else { return }
        set(.failed(errorCode: "bridge_error", retryable: false))
    }

    /// The first `bridge_ready` is answered with `initialize`. A later one means the page reloaded:
    /// before activation it is answered again; after, the answers typed so far are gone, so the
    /// controller fails without a retry.
    private func handleBridgeReady() {
        let wasSeen = bridgeReadySeen
        bridgeReadySeen = true
        stopClock(onAnswer: "bridge_ready")
        switch state {
        case .preparing, .prepared, .activating:
            break
        case .readyToShow, .visible, .submitting:
            if wasSeen {
                set(.failed(errorCode: "reloaded", retryable: false))
            }
            return
        default:
            return
        }
        if activated {
            set(.failed(errorCode: "reloaded", retryable: false))
            return
        }
        // Never hand the token to a form whose deadline passed while the page was loading.
        guard !expireIfPastDeadline() else { return }
        if wasSeen {
            // The page reloaded by itself: when that load started is unknown, so its form load time
            // is not reported, and the earlier load's time is never reused (BR-5b).
            formLoadStartNs = nil
            tracking.formLoadStarted()
        }
        retryIsActivation = false
        set(.preparing)
        send(.initialize(preparationToken: experience.preparationToken, presentation: presentation))
    }

    /// A `prepared` or `activated` from a form whose failure the app was told is retryable: the page
    /// ran its own retry and is listening again, so nothing needs reloading and the app's `retry()`
    /// has nothing left to do.
    private func resumeAfterPageRecovered() {
        retryIsReload = false
        retryIsActivation = false
        retryQueued = false
    }

    // MARK: Outgoing

    private func sendActivate() {
        // A form is not activated with an authorization that has lapsed since it was prepared.
        guard !expireIfPastDeadline() else { return }
        set(.activating)
        send(.activate)
    }

    @discardableResult
    private func send(_ message: AppMessage) -> Bool {
        do {
            let text = try message.encode(
                instanceId: experience.formInstanceId,
                channel: channel,
                exchanged: exchanged,
                allowedPrefillKeys: requestedKeys
            )
            exchanged.insert(message.wireType)
            transport.send(text)
            if let deadline = LeadFormBridge.Limits.handshakeDeadlines.first(where: {
                $0.startsWhen == .sent && $0.startsAfter.contains(message.wireType)
            }) {
                startClock(deadline)
            }
            return true
        } catch {
            let reason = (error as? BridgeRejection)?.description ?? "not encodable"
            logger
                .warning(
                    "Lead form bridge could not send \(message.wireType, privacy: .public): \(reason, privacy: .public)"
                )
            if !isFinished {
                set(.failed(errorCode: "bridge_error", retryable: false))
            }
            return false
        }
    }

    // MARK: Prefill

    /// Asks the app's provider for the requested values it holds, then sends `prefill` once.
    /// With nothing to ask, it is sent at once.
    private func startPrefill() {
        guard !prefillStarted else { return }
        prefillStarted = true
        let generation = generation
        let current = optIn.snapshot()
        guard current.generation == generation, let provider = current.provider else {
            send(.prefill(values: [:]))
            return
        }
        let keys = requestedKeys.intersection(provider.availableKeys)
        guard !keys.isEmpty else {
            send(.prefill(values: [:]))
            return
        }
        let timeoutMs = prefillTimeoutMs
        Task { [weak self] in
            let values = await LeadFormPrefill.lookup(keys: keys, provider: provider, timeoutMs: timeoutMs)
            self?.sendPrefill(values, generation: generation)
        }
    }

    /// A result for an older opt-in or user, or for a form that ended, is discarded unsent.
    private func sendPrefill(_ values: [StandardAttributeKey: String], generation: Int) {
        guard !isDisposed, generation == optIn.generation, state == .activating else { return }
        send(.prefill(values: values))
    }

    private func set(_ newState: LeadFormState) {
        guard !isDisposed, newState != state else { return }
        state = newState
        switch newState {
        case .failed(_, retryable: false), .expired:
            cancelExpiry()
            fallthrough
        case .failed:
            // A form that can no longer be shown stops counting against the hidden-form bound, and
            // nothing is waited for any more.
            stopClocks()
            optIn.hiddenFormGate.release(self)
        case .submitted:
            stopClocks()
        default:
            break
        }
        delegate?.leadFormController(self, didChange: newState)
    }

    // MARK: Helpers

    private func launchURL() -> URL {
        guard var components = URLComponents(url: experience.launchUrl, resolvingAgainstBaseURL: false) else {
            return experience.launchUrl
        }
        components.fragment = "instanceId=\(experience.formInstanceId)&channel=\(channel)"
        return components.url ?? experience.launchUrl
    }

    private static func mintChannel() -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")
        var generator = SystemRandomNumberGenerator()
        return String((0 ..< 32).map { _ in alphabet[Int.random(in: 0 ..< alphabet.count, using: &generator)] })
    }
}

// MARK: - Factory

@MainActor
public extension AdMoai {
    /// Creates the controller for one Lead Generation form, or `nil` when the app did not opt in
    /// (``enableInteractiveExperiences(valueProvider:)``) or the platform has no secure form view.
    func makeLeadFormController(
        for experience: LeadGenerationExperience,
        presentation: LeadFormPresentation
    ) -> LeadFormController? {
        guard interactiveExperienceBox.isEnabled else { return nil }
        // The id travels in the launch address and in every bridge message: one the contract would
        // refuse (or that could add a fragment parameter) gets no form at all.
        guard LeadFormBridge.isContractInstanceId(experience.formInstanceId) else {
            config.logger.warning("Lead form not created: the descriptor's formInstanceId is malformed")
            return nil
        }
        #if canImport(WebKit)
            return LeadFormController(
                experience: experience,
                presentation: presentation,
                transport: SecureFormWebView(launchURL: experience.launchUrl, logger: config.logger),
                logger: config.logger,
                optIn: interactiveExperienceBox,
                fireTracking: { url, done in dispatchTracking(url: url.absoluteString, completion: done) }
            )
        #else
            return nil
        #endif
    }
}

// MARK: - Hidden-form bound

/// Counts the forms that are preparing or prepared without ever having been opened, and queues the
/// ones past the bound. Owned by ``InteractiveExperienceBox``, so every copy of `AdMoai` shares it.
@MainActor
final class HiddenFormGate {
    private struct Entry {
        weak var controller: LeadFormController?
    }

    private let limit: Int
    private var counted: [Entry] = []
    private var queued: [Entry] = []

    nonisolated init(limit: Int = LeadFormBridge.Limits.maxHiddenPreparedForms) {
        self.limit = limit
    }

    /// True when `controller` may start preparing now (it holds a slot); false when it was queued
    /// and ``LeadFormController/startQueuedPrepare()`` will be called when a slot frees.
    func acquire(_ controller: LeadFormController) -> Bool {
        prune()
        if counted.contains(where: { $0.controller === controller }) {
            return true
        }
        if counted.count < limit {
            counted.append(Entry(controller: controller))
            return true
        }
        if !queued.contains(where: { $0.controller === controller }) {
            queued.append(Entry(controller: controller))
        }
        return false
    }

    /// `controller` was opened, disposed or failed: it holds no slot and waits for none.
    func release(_ controller: LeadFormController) {
        counted.removeAll { $0.controller === controller }
        queued.removeAll { $0.controller === controller }
        promote()
    }

    /// A counted controller was released from memory, which frees its slot without a call.
    func slotMayHaveFreed() {
        promote()
    }

    private func prune() {
        counted.removeAll { $0.controller == nil }
        queued.removeAll { $0.controller == nil }
    }

    private func promote() {
        prune()
        while counted.count < limit, !queued.isEmpty {
            let next = queued.removeFirst()
            guard let controller = next.controller else { continue }
            counted.append(next)
            controller.startQueuedPrepare()
        }
    }
}
