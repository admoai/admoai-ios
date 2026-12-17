@_spi(Testing) @testable import AdMoai
import Foundation
import Testing
#if canImport(OSLog)
    import OSLog
#endif

/// The scenarios of `Sources/AdMoai/FormLifecycle.feature`, one test per scenario. A controller is
/// driven through a fake transport, a manual scheduler and a hand-moved monotonic clock.
@MainActor
struct FormLifecycleTests {
    private static let instanceId = "form_instance_01KG000000000000000000N001"
    private static let step1 = "form_stage_01KG000000000000000000S001"
    private static let step2 = "form_stage_01KG000000000000000000S002"
    private static let unknownStep = "form_stage_01KG000000000000000000S009"
    private static let deadlineMs = 60000

    private final class FakeTransport: LeadFormTransport {
        var onMessage: ((String) -> Void)?
        var onLoadFailed: ((LeadFormLoadFailure) -> Void)?
        var onCommit: (() -> Void)?
        private(set) var loads: [URL] = []
        private(set) var sentTexts: [String] = []
        private(set) var teardowns = 0

        func load(_ url: URL) {
            loads.append(url)
            onCommit?()
        }

        func send(_ message: String) {
            sentTexts.append(message)
        }

        func teardown() {
            teardowns += 1
        }
    }

    private final class Recorder: LeadFormControllerDelegate {
        var states: [LeadFormState] = []

        func leadFormController(_: LeadFormController, didChange state: LeadFormState) {
            states.append(state)
        }

        func leadFormControllerDidRequestClose(_: LeadFormController) {}
        func leadFormController(_: LeadFormController, openExternalURL _: URL, purpose _: LeadFormLinkPurpose) {}
    }

    /// A scheduler the test advances by hand.
    @MainActor
    private final class ManualScheduler: LeadFormScheduler {
        final class Item: LeadFormCancellable {
            let at: Int
            let action: @MainActor () -> Void
            var cancelled = false
            var fired = false

            init(at: Int, action: @escaping @MainActor () -> Void) {
                self.at = at
                self.action = action
            }

            func cancel() {
                cancelled = true
            }
        }

        private var elapsed = 0
        private var items: [Item] = []

        func schedule(afterMs: Int, _ action: @escaping @MainActor () -> Void) -> LeadFormCancellable {
            let item = Item(at: elapsed + afterMs, action: action)
            items.append(item)
            return item
        }

        func advance(ms: Int) {
            elapsed += ms
            for item in items where !item.cancelled && !item.fired && item.at <= elapsed {
                item.fired = true
                item.action()
            }
        }
    }

    /// The device's monotonic clock, in nanoseconds, moved by hand.
    private final class Monotonic {
        var ns: UInt64 = 5_000_000_000_000

        func advance(ms: Int) {
            ns += UInt64(ms) * 1_000_000
        }
    }

    /// Collects the tracking URLs the controller fires; the beacon always reports delivered.
    private final class Fired: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [URL] = []

        func add(_ url: URL) {
            lock.lock()
            items.append(url)
            lock.unlock()
        }

        var urls: [URL] {
            lock.lock()
            defer { lock.unlock() }
            return items
        }
    }

    private static func waitUntil(_ condition: @MainActor () -> Bool) async {
        for _ in 0 ..< 400 where !condition() {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    /// Lets any beacon that was wrongly fired reach the recorder before the test looks.
    private static func settle() async {
        try? await Task.sleep(nanoseconds: 50_000_000)
    }

    @MainActor
    private final class Harness {
        let transport = FakeTransport()
        let recorder = Recorder()
        let scheduler = ManualScheduler()
        let monotonic = Monotonic()
        let fired = Fired()
        let controller: LeadFormController

        init(
            _ type: FormExperienceType,
            withTiming: Bool = false,
            optIn given: InteractiveExperienceBox? = nil,
            deadlineInMs: Int = FormLifecycleTests.deadlineMs
        ) {
            // With no box, a survey gets one where surveys are declared, as `makeFormController` requires.
            let optIn = given ?? InteractiveExperienceBox()
            if given == nil, type == .preferenceCollector {
                optIn.setPreferenceCollector(true)
            }
            let monotonic = monotonic
            let fired = fired
            let timing = DecisionTiming(latencyMs: 87, requestId: "8f14e45f-ceea-467a-9575-a1d4b0e3c7a1")
            let form = FormExperience(
                type: type,
                formId: "form_1",
                preparedVersionId: "form_version_01KG000000000000000000V002",
                formInstanceId: FormLifecycleTests.instanceId,
                expiresAt: Date().addingTimeInterval(3600),
                launchUrl: URL(string: "https://forms.example.invalid/launch?x=1")!,
                prefillAttributeKeys: type == .leadGeneration ? [.email] : [],
                preparationToken: "tok_SECRET_123",
                // Negative: the serve's deadline passed before this controller was made.
                deadlineMonotonicNs: UInt64(Int64(monotonic.ns) + Int64(deadlineInMs) * 1_000_000),
                timingTag: DecisionTimingTag(withTiming ? timing : nil)
            )
            controller = LeadFormController(
                form: form,
                presentation: .inline,
                transport: transport,
                logger: Logger(subsystem: "test", category: "FormLifecycleTests"),
                monotonicNowNs: { monotonic.ns },
                scheduler: scheduler,
                optIn: optIn,
                fireTracking: { url, done in
                    fired.add(url)
                    done(true)
                },
                retryDelaysMs: [5, 5]
            )
            controller.delegate = recorder
        }

        var sentTypes: [String] {
            transport.sentTexts.compactMap { try? BridgeEnvelope.decode($0).get().type }
        }

        func runtime(_ type: String, _ payload: [String: JSONValue] = [:]) {
            let text = try? BridgeEnvelope(
                type: type, instanceId: FormLifecycleTests.instanceId,
                channel: controller.channel, payload: payload
            ).encoded()
            transport.onMessage?(text ?? "")
        }

        func prepare() {
            controller.prepare()
            runtime("bridge_ready", ["runtimeVersion": .string("1.0.0"), "bridgeVersion": .string("1")])
            runtime("prepared", ["preparedVersionId": .string("form_version_01KG000000000000000000V002")])
        }

        func activated(survey: Bool = true) {
            var payload: [String: JSONValue] = [
                "formVersionId": .string("form_version_01KG000000000000000000V002"),
                "requestedAttributeKeys": .array(survey ? [] : [.string("email")]),
                "events": .array([
                    .object(["name": .string("form_open"), "url": .string("https://api.example.invalid/track?t=open")]),
                ]),
            ]
            if survey {
                payload["formType"] = .string("preference_collector")
            }
            runtime("activated", payload)
        }

        func open() {
            controller.open()
            runtime("bridge_ready", ["runtimeVersion": .string("1.0.0"), "bridgeVersion": .string("1")])
            runtime("prepared", ["preparedVersionId": .string("form_version_01KG000000000000000000V002")])
        }

        /// A survey tapped, activated and shown.
        func reachVisible() {
            open()
            activated()
            controller.surfaceDidBecomeVisible()
        }

        func stepEvent(_ stepId: String, _ tag: String) {
            runtime("step_event", [
                "stepId": .string(stepId),
                "url": .string("https://api.example.invalid/track?t=\(tag)"),
            ])
        }

        func reach(_ stepId: String) {
            runtime("event", ["name": .string("form_stage_reach"), "stepId": .string(stepId)])
        }
    }

    // MARK: - Step events

    // Scenario: Each step's URL is fired once when the page reports the step reached
    @Test func eachStepURLIsFiredOnceWhenThePageReportsTheStepReached() async {
        let h = Harness(.preferenceCollector, withTiming: true)
        h.reachVisible()
        h.stepEvent(Self.step1, "s1")
        h.stepEvent(Self.step2, "s2")
        h.reach(Self.step1)
        h.reach(Self.step2)
        h.reach(Self.step1)
        await Self.waitUntil { h.fired.urls.count >= 2 }
        await Self.settle()
        let urls = h.fired.urls.map(\.absoluteString)
        #expect(urls.count == 2)
        let timing = "sdk_decision_latency_ms=87&sdk_decision_request_id=8f14e45f-ceea-467a-9575-a1d4b0e3c7a1"
        for tag in ["s1", "s2"] {
            let matches = urls.filter { $0.hasPrefix("https://api.example.invalid/track?t=\(tag)&") }
            #expect(matches.count == 1)
            #expect(matches.first?.contains(timing) == true)
            // Only the timing values are added: no step identity ever reaches the URL.
            #expect(matches.first?.contains("stepId") == false)
            #expect(matches.first?.contains("form_stage") == false)
        }
    }

    // Scenario: A step the page never announced is dropped, never fatal
    @Test func aStepThePageNeverAnnouncedIsDroppedNeverFatal() async {
        let h = Harness(.preferenceCollector)
        h.reachVisible()
        h.stepEvent(Self.step1, "s1")
        h.reach(Self.unknownStep)
        await Self.settle()
        #expect(h.fired.urls.isEmpty)
        #expect(h.controller.state == .visible)
    }

    // Scenario: A repeated step_event keeps the first URL
    @Test func aRepeatedStepEventKeepsTheFirstURL() async {
        let h = Harness(.preferenceCollector)
        h.reachVisible()
        h.stepEvent(Self.step1, "first")
        h.stepEvent(Self.step1, "second")
        h.reach(Self.step1)
        await Self.waitUntil { !h.fired.urls.isEmpty }
        await Self.settle()
        #expect(h.fired.urls.map(\.absoluteString) == ["https://api.example.invalid/track?t=first"])
    }

    // Scenario: A reloaded page replaces the step URLs but never fires a step twice
    @Test func aReloadedPageReplacesTheStepURLsButNeverFiresAStepTwice() async {
        let h = Harness(.preferenceCollector)
        h.reachVisible()
        h.stepEvent(Self.step1, "old1")
        h.reach(Self.step1)
        await Self.waitUntil { h.fired.urls.count == 1 }
        // The page is activated again: the table is replaced, the fired set is kept.
        let steps = FormStepEvents()
        steps.stepEvent(stepId: Self.step1, url: URL(string: "https://api.example.invalid/track?t=old1")!)
        #expect(steps.reached(stepId: Self.step1) != nil)
        steps.activatedAgain()
        steps.stepEvent(stepId: Self.step1, url: URL(string: "https://api.example.invalid/track?t=new1")!)
        steps.stepEvent(stepId: Self.step2, url: URL(string: "https://api.example.invalid/track?t=new2")!)
        #expect(steps.reached(stepId: Self.step1) == nil)
        #expect(steps.reached(stepId: Self.step2)?.absoluteString == "https://api.example.invalid/track?t=new2")
        #expect(steps.reached(stepId: Self.step2) == nil)
    }

    // Scenario: A lead form never fires step events
    @Test func aLeadFormNeverFiresStepEvents() async {
        let h = Harness(.leadGeneration)
        h.open()
        h.activated(survey: false)
        h.runtime("prefill_applied")
        h.controller.surfaceDidBecomeVisible()
        h.stepEvent(Self.step1, "s1")
        h.reach(Self.step1)
        await Self.settle()
        #expect(h.fired.urls.isEmpty)
        #expect(h.controller.state == .visible)
    }

    // MARK: - Expiry before activation

    // Scenario: A survey not opened by its deadline expires by itself, so its tap is never billed
    @Test func aSurveyNotOpenedByItsDeadlineExpiresByItself() {
        let h = Harness(.preferenceCollector)
        h.prepare()
        #expect(h.controller.state == .prepared)
        h.monotonic.advance(ms: Self.deadlineMs)
        h.scheduler.advance(ms: Self.deadlineMs)
        #expect(h.controller.state == .expired)
        #expect(h.recorder.states.last == .expired)
        #expect(h.transport.teardowns >= 1)
        h.controller.prepare()
        h.controller.open()
        #expect(h.controller.state == .expired)
        #expect(h.transport.loads.count == 1)
    }

    // Scenario: A survey whose deadline passed while the app was away expires when the app comes back
    @Test func aSurveyWhoseDeadlinePassedWhileTheAppWasAwayExpiresWhenTheAppComesBack() {
        let h = Harness(.preferenceCollector)
        h.prepare()
        h.controller.appDidEnterBackground()
        h.monotonic.advance(ms: Self.deadlineMs * 2)
        h.scheduler.advance(ms: Self.deadlineMs * 2)
        #expect(h.controller.state == .prepared)
        h.controller.appWillEnterForeground()
        #expect(h.controller.state == .expired)
    }

    // Scenario: Time in the background still counts towards a survey's deadline
    @Test func timeInTheBackgroundStillCountsTowardsASurveysDeadline() {
        let h = Harness(.preferenceCollector)
        h.prepare()
        let half = Self.deadlineMs / 2
        h.controller.appDidEnterBackground()
        h.monotonic.advance(ms: half)
        h.scheduler.advance(ms: half)
        h.controller.appWillEnterForeground()
        #expect(h.controller.state == .prepared)
        h.monotonic.advance(ms: Self.deadlineMs - half + 1)
        h.scheduler.advance(ms: Self.deadlineMs - half + 1)
        #expect(h.controller.state == .expired)
    }

    // Scenario: An opened survey is governed by its session, not by the preparation deadline
    @Test func anOpenedSurveyIsGovernedByItsSessionNotByThePreparationDeadline() {
        let h = Harness(.preferenceCollector)
        h.reachVisible()
        h.monotonic.advance(ms: Self.deadlineMs * 2)
        h.scheduler.advance(ms: Self.deadlineMs * 2)
        #expect(h.controller.state == .visible)
    }

    // Scenario: A survey whose timer wakes before the deadline still expires at the deadline
    @Test func aSurveyWhoseTimerWakesBeforeTheDeadlineStillExpiresAtTheDeadline() {
        let h = Harness(.preferenceCollector)
        h.prepare()
        // The timer fires on schedule while the deadline clock is still 1 ms short.
        h.monotonic.advance(ms: Self.deadlineMs - 1)
        h.scheduler.advance(ms: Self.deadlineMs)
        #expect(h.controller.state == .prepared)
        h.monotonic.advance(ms: 1)
        h.scheduler.advance(ms: 1)
        #expect(h.controller.state == .expired)
    }

    // Scenario: A survey tapped at its deadline expires instead of opening
    @Test func aSurveyTappedAtItsDeadlineExpiresInsteadOfOpening() {
        let h = Harness(.preferenceCollector)
        h.prepare()
        h.monotonic.advance(ms: Self.deadlineMs)
        h.controller.open()
        #expect(h.controller.state == .expired)
        #expect(!h.sentTypes.contains("activate"))
    }

    // Scenario: A survey tapped while preparing that becomes ready after its deadline expires
    @Test func aSurveyTappedWhilePreparingThatBecomesReadyAfterItsDeadlineExpires() {
        let h = Harness(.preferenceCollector)
        h.controller.open()
        #expect(h.controller.state == .preparing)
        h.monotonic.advance(ms: Self.deadlineMs)
        h.runtime("bridge_ready", ["runtimeVersion": .string("1.0.0"), "bridgeVersion": .string("1")])
        h.runtime("prepared", ["preparedVersionId": .string("form_version_01KG000000000000000000V002")])
        #expect(h.controller.state == .expired)
        #expect(!h.sentTypes.contains("activate"))
    }

    // Scenario: A tapped survey is judged by open, not by its own expiry
    @Test func aTappedSurveyIsJudgedByOpenNotByItsOwnExpiry() {
        let h = Harness(.preferenceCollector)
        h.prepare()
        h.controller.open()
        #expect(h.controller.state == .activating)
        h.monotonic.advance(ms: Self.deadlineMs * 2)
        h.scheduler.advance(ms: Self.deadlineMs * 2)
        #expect(h.controller.state != .expired)
    }

    // Scenario: The lead opt-out closes lead forms and leaves surveys open
    @Test func theLeadOptOutClosesLeadFormsAndLeavesSurveysOpen() async {
        final class Provider: LeadFormValueProvider {
            let availableKeys: Set<StandardAttributeKey> = [.email]
        }
        let box = InteractiveExperienceBox()
        box.set(Provider())
        box.setPreferenceCollector(true)
        let survey = Harness(.preferenceCollector, optIn: box)
        let lead = Harness(.leadGeneration, optIn: box)

        box.set(nil)
        await Self.waitUntil { lead.controller.state == .disposed }
        await Self.settle()
        #expect(lead.controller.state == .disposed)
        #expect(survey.controller.state != .disposed)

        // A user change still closes both.
        box.userDidChange()
        await Self.waitUntil { survey.controller.state == .disposed }
        #expect(survey.controller.state == .disposed)
    }

    // Scenario: A lead form keeps expiring only when the app calls it
    @Test func aLeadFormKeepsExpiringOnlyWhenTheAppCallsIt() {
        let h = Harness(.leadGeneration)
        h.prepare()
        h.monotonic.advance(ms: Self.deadlineMs)
        h.scheduler.advance(ms: Self.deadlineMs)
        #expect(h.controller.state == .prepared)
        h.controller.open()
        #expect(h.controller.state == .expired)
    }

    // MARK: - Recovery

    // Scenario: Offline at preparation gives a retryable failure and keeps the app usable
    @Test func offlineAtPreparationGivesARetryableFailure() {
        let h = Harness(.preferenceCollector)
        h.controller.prepare()
        h.transport.onLoadFailed?(.transient)
        #expect(h.controller.state == .failed(errorCode: "temporary_failure", retryable: true))
        h.controller.retry()
        #expect(h.controller.state == .preparing)
        #expect(h.transport.loads.count == 2)
        #expect(h.transport.loads[0] == h.transport.loads[1])
    }

    // Scenario: A lost submit answer is recovered by the page, never by a new session
    @Test func aLostSubmitAnswerIsRecoveredByThePageNeverByANewSession() {
        let h = Harness(.preferenceCollector)
        h.reachVisible()
        h.runtime("submitting")
        #expect(h.controller.state == .submitting)
        h.runtime("submit_failed", ["errorCode": .string("temporary_failure"), "retryable": .bool(true)])
        #expect(h.controller.state == .visible)
        #expect(h.transport.loads.count == 1)
    }

    // Scenario: A survey whose renderer is lost after activation fails safely
    @Test func aSurveyWhoseRendererIsLostAfterActivationFailsSafely() {
        let h = Harness(.preferenceCollector)
        h.reachVisible()
        h.transport.onLoadFailed?(.rendererLost)
        #expect(h.controller.state == .failed(errorCode: "renderer_gone", retryable: false))
        h.controller.retry()
        #expect(h.transport.loads.count == 1)
        #expect(h.controller.state == .failed(errorCode: "renderer_gone", retryable: false))
    }

    // Scenario: Hiding and showing a survey counts no second open
    @Test func hidingAndShowingASurveyCountsNoSecondOpen() async {
        let h = Harness(.preferenceCollector)
        h.reachVisible()
        h.runtime("event", ["name": .string("form_open")])
        h.controller.surfaceDidBecomeHidden()
        h.controller.surfaceDidBecomeVisible()
        h.runtime("event", ["name": .string("form_open")])
        #expect(h.sentTypes.suffix(3) == ["became_visible", "became_hidden", "became_visible"][...])
        await Self.waitUntil { !h.fired.urls.isEmpty }
        await Self.settle()
        #expect(h.fired.urls.count == 1)
    }

    // MARK: - Reopening a survey

    /// The serve's 15-minute deadline, and a time past it.
    private static let serveDeadlineMs = 15 * 60000
    private static func servedMinutesAgo(_ minutes: Int) -> Int {
        serveDeadlineMs - minutes * 60000
    }

    private static func declaredBox() -> InteractiveExperienceBox {
        let box = InteractiveExperienceBox()
        box.setPreferenceCollector(true)
        return box
    }

    // Scenario: An opened survey reopens with a new controller after the serve deadline
    @Test func anOpenedSurveyReopensWithANewControllerAfterTheServeDeadline() {
        let box = Self.declaredBox()
        let first = Harness(.preferenceCollector, optIn: box)
        first.reachVisible()
        first.stepEvent("step_1", "s1")
        first.reach("step_1")
        first.controller.dispose()

        let reopened = Harness(.preferenceCollector, optIn: box, deadlineInMs: Self.servedMinutesAgo(20))
        #expect(reopened.controller.state == .idle)
        reopened.scheduler.advance(ms: Self.serveDeadlineMs)
        #expect(reopened.controller.state == .idle, "no local expiry runs for an opened survey")
        reopened.open()
        #expect(reopened.sentTypes.contains("activate"))
        reopened.activated()
        reopened.controller.surfaceDidBecomeVisible()
        #expect(reopened.controller.state == .visible)
        #expect(!reopened.recorder.states.contains(.expired))
        #expect(reopened.transport.loads.count == 1)
        let load = reopened.transport.loads.first
        #expect(load?.absoluteString.hasPrefix("https://forms.example.invalid/launch?x=1#") == true)
        #expect(load?.fragment?.contains("instanceId=\(Self.instanceId)") == true)
    }

    // Scenario: A survey never opened expires after the serve deadline as before
    @Test func aSurveyNeverOpenedExpiresAfterTheServeDeadlineAsBefore() {
        let h = Harness(.preferenceCollector, optIn: Self.declaredBox(), deadlineInMs: Self.servedMinutesAgo(16))
        h.controller.open()
        #expect(h.controller.state == .expired)
        #expect(h.transport.loads.isEmpty)
    }

    // Scenario: A survey tapped but never activated is not an opened survey
    @Test func aSurveyTappedButNeverActivatedIsNotAnOpenedSurvey() {
        let box = Self.declaredBox()
        let first = Harness(.preferenceCollector, optIn: box)
        first.open()
        #expect(first.controller.state == .activating)
        first.controller.dispose()

        let again = Harness(.preferenceCollector, optIn: box, deadlineInMs: Self.servedMinutesAgo(20))
        again.controller.open()
        #expect(again.controller.state == .expired)
        #expect(again.transport.loads.isEmpty)
    }

    // Scenario: A user change forgets which surveys were opened
    @Test func aUserChangeForgetsWhichSurveysWereOpened() {
        let box = Self.declaredBox()
        let first = Harness(.preferenceCollector, optIn: box)
        first.reachVisible()
        first.controller.dispose()
        box.userDidChangeNow()

        let again = Harness(.preferenceCollector, optIn: box, deadlineInMs: Self.servedMinutesAgo(20))
        again.controller.open()
        #expect(again.controller.state == .expired)
        #expect(again.transport.loads.isEmpty)
    }

    // Scenario: An activation after a user change does not mark the survey opened
    @Test func anActivationAfterAUserChangeDoesNotMarkTheSurveyOpened() {
        let box = Self.declaredBox()
        let first = Harness(.preferenceCollector, optIn: box)
        first.open()
        box.userDidChange() // the disposal is queued, not yet run
        first.activated()

        let again = Harness(.preferenceCollector, optIn: box, deadlineInMs: Self.servedMinutesAgo(20))
        again.controller.open()
        #expect(again.controller.state == .expired)
        #expect(again.transport.loads.isEmpty)
    }

    // Scenario: An activation after surveys were withdrawn does not mark the survey opened
    @Test func anActivationAfterSurveysWereWithdrawnDoesNotMarkTheSurveyOpened() {
        let box = Self.declaredBox()
        let first = Harness(.preferenceCollector, optIn: box)
        first.open()
        box.setPreferenceCollector(false) // the disposal is queued, not yet run
        first.activated()
        box.setPreferenceCollector(true)

        let again = Harness(.preferenceCollector, optIn: box, deadlineInMs: Self.servedMinutesAgo(20))
        again.controller.open()
        #expect(again.controller.state == .expired)
        #expect(again.transport.loads.isEmpty)
    }

    // Scenario: A reopened survey ends only when the page reports the engine's expiry
    @Test func aReopenedSurveyEndsOnlyWhenThePageReportsTheEnginesExpiry() {
        let box = Self.declaredBox()
        let first = Harness(.preferenceCollector, optIn: box)
        first.reachVisible()
        first.controller.dispose()

        let reopened = Harness(.preferenceCollector, optIn: box, deadlineInMs: Self.servedMinutesAgo(75))
        reopened.prepare()
        #expect(reopened.controller.state == .prepared, "the serve's expiry is not the session's")
        reopened.controller.open()
        #expect(reopened.controller.state == .activating)
        // The session's 60 minutes from the first open are the engine's to judge; the page says so.
        reopened.runtime("prepare_failed", ["errorCode": .string("expired"), "retryable": .bool(false)])
        #expect(reopened.controller.state == .expired)
    }

    // Scenario: A survey hidden without being disposed shows again after the serve deadline
    @Test func aSurveyHiddenWithoutBeingDisposedShowsAgainAfterTheServeDeadline() {
        let h = Harness(.preferenceCollector)
        h.reachVisible()
        h.controller.surfaceDidBecomeHidden()
        #expect(h.controller.state == .readyToShow)
        h.monotonic.advance(ms: 20 * 60000)
        h.scheduler.advance(ms: 20 * 60000)
        h.controller.surfaceDidBecomeVisible()
        #expect(h.controller.state == .visible)
        #expect(h.transport.loads.count == 1)
        #expect(!h.recorder.states.contains(.expired))
    }

    // Scenario: A lead form is never reopened past its deadline
    @Test func aLeadFormIsNeverReopenedPastItsDeadline() {
        final class Provider: LeadFormValueProvider {
            let availableKeys: Set<StandardAttributeKey> = [.email]
        }
        let provider = Provider()
        let box = InteractiveExperienceBox()
        box.set(provider)
        let first = Harness(.leadGeneration, optIn: box)
        first.open()
        first.activated(survey: false)
        first.controller.dispose()

        let again = Harness(.leadGeneration, optIn: box, deadlineInMs: -1)
        again.controller.open()
        #expect(again.controller.state == .expired)
        #expect(again.transport.loads.isEmpty)
        withExtendedLifetime(provider) {}
    }
}
