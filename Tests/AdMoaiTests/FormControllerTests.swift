@_spi(Testing) @testable import AdMoai
import Foundation
import Testing
#if canImport(OSLog)
    import OSLog
#endif

/// The scenarios of `Sources/AdMoai/FormController.feature`, one test per scenario. A creative is
/// decoded from the contract pack's descriptor; a controller is driven through a fake transport.
@MainActor
struct FormControllerTests {
    private static let config = SDKConfig(baseUrl: "https://api.mock.admoai.com", apiVersion: "2025-11-01")
    private static let instanceId = "form_instance_01KG000000000000000000N001"
    private static let surveyReceipt = "response_01KG000000000000000000R001"
    private static let leadReceipt = "lead_01KG000000000000000000W001"

    private final class FakeTransport: LeadFormTransport {
        var onMessage: ((String) -> Void)?
        var onLoadFailed: ((LeadFormLoadFailure) -> Void)?
        var onCommit: (() -> Void)?
        private(set) var loads: [URL] = []
        private(set) var sentTexts: [String] = []
        private(set) var teardowns = 0
        var commitsOnLoad = true

        func load(_ url: URL) {
            loads.append(url)
            if commitsOnLoad {
                onCommit?()
            }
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

    @MainActor
    private final class ManualScheduler: LeadFormScheduler {
        final class Item: LeadFormCancellable {
            func cancel() {}
        }

        func schedule(afterMs _: Int, _: @escaping @MainActor () -> Void) -> LeadFormCancellable {
            Item()
        }
    }

    private final class Provider: LeadFormValueProvider {
        let availableKeys: Set<StandardAttributeKey> = [.email]

        func value(for key: StandardAttributeKey) async -> String? {
            key == .email ? "ana@example.invalid" : nil
        }
    }

    // MARK: - Creatives

    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/interactive-experience")

    private static func leadDescriptor() throws -> [String: Any] {
        let data = try Data(contentsOf: fixtures.appendingPathComponent("decision/creative-descriptor.json"))
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(root["interactiveExperience"] as? [String: Any])
    }

    private static func surveyDescriptor() throws -> [String: Any] {
        var object = try leadDescriptor()
        object["type"] = "preference_collector"
        object.removeValue(forKey: "prefillAttributeKeys")
        return object
    }

    /// A decoded creative carrying the given descriptor (or none).
    private static func creative(_ experience: Any?) throws -> Creative {
        var fields = """
        "contents": [{"key": "title", "value": "Hi", "type": "string"}],
        "advertiser": {"id": "adv-a"},
        "tracking": {},
        "metadata": {"adId": "ad-a", "creativeId": "a", "templateId": "t", "placementId": "p", "priority": "standard"}
        """
        if let experience {
            let data = try JSONSerialization.data(withJSONObject: experience, options: [.fragmentsAllowed])
            fields += ", \"interactiveExperience\": \(String(decoding: data, as: UTF8.self))"
        }
        let body = "[{\"placement\": \"slot\", \"creatives\": [{\(fields)}]}]"
        let response = try JSONDecoder().decode(DecisionResponse.self, from: Data(body.utf8))
        return try #require(response.first?.creatives?.first)
    }

    private static func sdk(secureView: Bool = true) -> AdMoai {
        let sdk = AdMoai(config: config)
        sdk.interactiveExperienceBox.platformSupportsSecureFormView = secureView
        return sdk
    }

    /// Asserts the factory gave a controller where the host can show a secure view, and that the
    /// SDK decided to give one everywhere else.
    private static func expectController(
        _ sdk: AdMoai, _ creative: Creative, formType: FormExperienceType
    ) {
        #expect(creative.formExperience?.type == formType)
        #expect(sdk.interactiveExperienceBox.isEnabled(for: formType))
        #if canImport(WebKit) && canImport(UIKit)
            let controller = sdk.makeFormController(for: creative, presentation: .inline)
            #expect(controller != nil)
            #expect(controller?.formType == formType)
        #endif
    }

    // MARK: - Controller harness

    private struct Sent: Equatable {
        let type: String
        let payload: [String: JSONValue]
    }

    @MainActor
    private final class Harness {
        let transport = FakeTransport()
        let recorder = Recorder()
        let scheduler = ManualScheduler()
        let controller: LeadFormController

        /// With no `box`, a survey gets one where surveys are declared, as `makeFormController` requires.
        init(_ type: FormExperienceType, box given: InteractiveExperienceBox? = nil) {
            let box = given ?? InteractiveExperienceBox()
            if given == nil, type == .preferenceCollector {
                box.setPreferenceCollector(true)
            }
            let form = FormExperience(
                type: type,
                formId: "form_1",
                preparedVersionId: "form_version_01KG000000000000000000V002",
                formInstanceId: FormControllerTests.instanceId,
                expiresAt: Date().addingTimeInterval(3600),
                launchUrl: URL(string: "https://forms.example.invalid/launch?x=1")!,
                prefillAttributeKeys: type == .leadGeneration ? [.email] : [],
                preparationToken: "tok_SECRET_123"
            )
            controller = Self.make(form, transport, scheduler, box)
            controller.delegate = recorder
        }

        init(lead experience: LeadGenerationExperience, box: InteractiveExperienceBox) {
            controller = LeadFormController(
                experience: experience,
                presentation: .inline,
                transport: transport,
                logger: Logger(subsystem: "test", category: "FormControllerTests"),
                scheduler: scheduler,
                optIn: box,
                prefillTimeoutMs: Harness.prefillTimeoutMs
            )
            controller.delegate = recorder
        }

        init(form: FormExperience, box: InteractiveExperienceBox) {
            controller = Self.make(form, transport, scheduler, box)
            controller.delegate = recorder
        }

        private static func make(
            _ form: FormExperience, _ transport: FakeTransport, _ scheduler: ManualScheduler,
            _ box: InteractiveExperienceBox
        ) -> LeadFormController {
            LeadFormController(
                form: form,
                presentation: .inline,
                transport: transport,
                logger: Logger(subsystem: "test", category: "FormControllerTests"),
                scheduler: scheduler,
                optIn: box,
                prefillTimeoutMs: Harness.prefillTimeoutMs
            )
        }

        /// The provider's lookup runs on the real clock, not the manual scheduler: a loaded CI
        /// simulator can take longer than the production 1.5 s, and an expired lookup sends empty
        /// values. These scenarios are not about that timeout (LeadFormControllerTests is).
        static let prefillTimeoutMs = 30000

        var sent: [Sent] {
            transport.sentTexts.compactMap {
                guard let envelope = try? BridgeEnvelope.decode($0).get() else { return nil }
                return Sent(type: envelope.type, payload: envelope.payload)
            }
        }

        var sentTypes: [String] {
            sent.map(\.type)
        }

        func runtime(
            _ type: String, _ payload: [String: JSONValue] = [:], instanceId: String = FormControllerTests.instanceId
        ) {
            let text = try? BridgeEnvelope(
                type: type, instanceId: instanceId,
                channel: controller.channel, payload: payload
            ).encoded()
            transport.onMessage?(text ?? "")
        }

        func prepare() {
            controller.open()
            runtime("bridge_ready", ["runtimeVersion": .string("1.0.0"), "bridgeVersion": .string("1")])
            runtime("prepared", ["preparedVersionId": .string("form_version_01KG000000000000000000V002")])
        }

        func surveyActivated() {
            runtime("activated", [
                "formVersionId": .string("form_version_01KG000000000000000000V002"),
                "requestedAttributeKeys": .array([]),
                "formType": .string("preference_collector"),
                "events": .array([]),
            ])
        }

        func leadActivated() {
            runtime("activated", [
                "formVersionId": .string("form_version_01KG000000000000000000V002"),
                "requestedAttributeKeys": .array([.string("email")]),
                "events": .array([]),
            ])
        }

        /// A lead page activated, with its prefill applied (the empty provider answers at once).
        func leadActivatedWithPrefillApplied() {
            leadActivated()
            runtime("prefill_applied")
        }

        func surveySubmitted() {
            runtime("submitted", [
                "responseId": .string(FormControllerTests.surveyReceipt),
                "submittedAt": .string("2026-11-12T15:20:00Z"),
            ])
        }

        func leadSubmitted() {
            runtime("submitted", [
                "leadId": .string(FormControllerTests.leadReceipt),
                "submittedAt": .string("2026-11-12T15:20:00Z"),
            ])
        }

        /// A lead page script through to visible, as the page would run it.
        func runLeadScript(instanceId: String, preparedVersionId: String) async {
            controller.open()
            runtime(
                "bridge_ready",
                ["runtimeVersion": .string("1.0.0"), "bridgeVersion": .string("1")],
                instanceId: instanceId
            )
            runtime("prepared", ["preparedVersionId": .string(preparedVersionId)], instanceId: instanceId)
            runtime("activated", [
                "formVersionId": .string("form_version_01KG000000000000000000V002"),
                "requestedAttributeKeys": .array([.string("email")]),
                "events": .array([]),
            ], instanceId: instanceId)
            for _ in 0 ..< 6000 where !sentTypes.contains("prefill") {
                try? await Task.sleep(nanoseconds: 5_000_000)
            }
            runtime("prefill_applied", instanceId: instanceId)
            controller.surfaceDidBecomeVisible()
        }
    }

    private static func waitUntil(_ condition: @MainActor () -> Bool) async {
        for _ in 0 ..< 400 where !condition() {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    // MARK: - Scenarios

    // Scenario: An app that did not declare surveys gets no controller for a survey creative
    @Test func anAppThatDidNotDeclareSurveysGetsNoControllerForASurveyCreative() throws {
        let sdk = Self.sdk()
        sdk.enableInteractiveExperiences(valueProvider: Provider())
        let creative = try Self.creative(Self.surveyDescriptor())
        #expect(creative.formExperience?.type == .preferenceCollector)
        #expect(sdk.makeFormController(for: creative, presentation: .inline) == nil)
    }

    // Scenario: An app that declared surveys gets a survey controller without a value provider
    @Test func anAppThatDeclaredSurveysGetsASurveyControllerWithoutAValueProvider() throws {
        let sdk = Self.sdk()
        sdk.enablePreferenceCollector()
        #expect(sdk.interactiveExperiencesEnabled == false)
        let creative = try Self.creative(Self.surveyDescriptor())
        Self.expectController(sdk, creative, formType: .preferenceCollector)
    }

    // Scenario: A platform without a secure form view gets no survey controller
    @Test func aPlatformWithoutASecureFormViewGetsNoSurveyController() throws {
        let sdk = Self.sdk(secureView: false)
        sdk.enablePreferenceCollector()
        let creative = try Self.creative(Self.surveyDescriptor())
        #expect(creative.formExperience != nil)
        #expect(sdk.makeFormController(for: creative, presentation: .inline) == nil)
    }

    // Scenario: A creative without a usable form gets no controller
    @Test func aCreativeWithoutAUsableFormGetsNoController() throws {
        let sdk = Self.sdk()
        sdk.enablePreferenceCollector()
        sdk.enableInteractiveExperiences(valueProvider: Provider())
        var unknown = try Self.surveyDescriptor()
        unknown["type"] = "quiz"
        var malformed = try Self.surveyDescriptor()
        malformed.removeValue(forKey: "launchUrl")
        for descriptor: Any? in [nil, unknown, malformed] {
            let creative = try Self.creative(descriptor)
            #expect(creative.formExperience == nil)
            #expect(sdk.makeFormController(for: creative, presentation: .inline) == nil)
        }
    }

    // Scenario: A lead creative opens through the general entry point exactly as through the lead-form one
    @Test func aLeadCreativeOpensThroughTheGeneralEntryPointAsThroughTheLeadFormOne() async throws {
        let sdk = Self.sdk()
        sdk.enableInteractiveExperiences(valueProvider: Provider())
        let creative = try Self.creative(Self.leadDescriptor())
        Self.expectController(sdk, creative, formType: .leadGeneration)
        // The contract pack's descriptor is long expired: drive the controllers with a live one.
        let lead = LeadGenerationExperience(
            formId: "form_1",
            preparedVersionId: "form_version_01KG000000000000000000V002",
            formInstanceId: Self.instanceId,
            launchUrl: URL(string: "https://forms.example.invalid/launch?x=1")!,
            expiresAt: Date().addingTimeInterval(3600),
            prefillAttributeKeys: [.email],
            preparationToken: "tok_SECRET_123"
        )

        let legacy = Harness(lead: lead, box: sdk.interactiveExperienceBox)
        let general = Harness(form: FormExperience(lead: lead), box: sdk.interactiveExperienceBox)
        for harness in [legacy, general] {
            await harness.runLeadScript(instanceId: lead.formInstanceId, preparedVersionId: lead.preparedVersionId)
        }
        #expect(general.sent == legacy.sent)
        let prefill = general.sent.first { $0.type == "prefill" }
        let expected: JSONValue = .object(["email": .string("ana@example.invalid")])
        #expect(prefill?.payload["values"] == expected)
        #expect(general.recorder.states == legacy.recorder.states)
        #expect(general.recorder.states.last == LeadFormState.visible)
        #expect(general.controller.formType == FormExperienceType.leadGeneration)
    }

    // Scenario: A survey is ready as soon as the page is activated, with no prefill exchanged
    @Test func aSurveyIsReadyAsSoonAsThePageIsActivatedWithNoPrefillExchanged() {
        let h = Harness(.preferenceCollector)
        h.prepare()
        #expect(h.controller.state == .activating)
        h.surveyActivated()
        #expect(h.controller.state == .readyToShow)
        #expect(!h.sentTypes.contains("prefill"))
        #expect(h.sentTypes == ["initialize", "activate"])
    }

    // Scenario: Showing a survey tells the page it became visible
    @Test func showingASurveyTellsThePageItBecameVisible() {
        let h = Harness(.preferenceCollector)
        h.prepare()
        h.surveyActivated()
        h.controller.surfaceDidBecomeVisible()
        #expect(h.sentTypes.last == "became_visible")
        #expect(h.controller.state == .visible)
    }

    // Scenario: A completed survey carries its response id as the receipt, never an answer
    @Test func aCompletedSurveyCarriesItsResponseIdAsTheReceipt() throws {
        let h = Harness(.preferenceCollector)
        h.prepare()
        h.surveyActivated()
        h.controller.surfaceDidBecomeVisible()
        h.runtime("submitting")
        #expect(h.controller.state == .submitting)
        h.surveySubmitted()
        guard case .submitted = h.controller.state else {
            Issue.record("expected submitted, got \(h.controller.state)")
            return
        }
        #expect(h.controller.state.responseId == Self.surveyReceipt)
    }

    // Scenario: A page of another type than its descriptor is never shown
    @Test(arguments: [
        (FormExperienceType.preferenceCollector, "activated as a lead form"),
        (FormExperienceType.leadGeneration, "activated as a survey"),
        (FormExperienceType.preferenceCollector, "submitted with a lead id"),
        (FormExperienceType.leadGeneration, "submitted with a response id"),
    ])
    func aPageOfAnotherTypeThanItsDescriptorIsNeverShown(type: FormExperienceType, message: String) {
        let h = Harness(type)
        h.prepare()
        if message.hasPrefix("submitted") {
            // A receipt only comes after the viewer submitted: bring the page to submitting first.
            type == .preferenceCollector ? h.surveyActivated() : h.leadActivatedWithPrefillApplied()
            h.controller.surfaceDidBecomeVisible()
            h.runtime("submitting")
            #expect(h.controller.state == .submitting)
        }
        switch message {
        case "activated as a lead form": h.leadActivated()
        case "activated as a survey": h.surveyActivated()
        case "submitted with a lead id": h.leadSubmitted()
        default: h.surveySubmitted()
        }
        #expect(h.controller.state == .failed(errorCode: "bridge_error", retryable: false))
        h.controller.retry()
        #expect(h.controller.state == .failed(errorCode: "bridge_error", retryable: false))
    }

    // Scenario: A submitted message with both or neither receipt id is refused
    @Test func aSubmittedMessageWithBothOrNeitherReceiptIdIsRefused() throws {
        let when = JSONValue.string("2026-11-12T15:20:00Z")
        let payloads: [[String: JSONValue]] = [
            ["leadId": .string(Self.leadReceipt), "responseId": .string(Self.surveyReceipt), "submittedAt": when],
            ["submittedAt": when],
        ]
        for payload in payloads {
            let text = try BridgeEnvelope(
                type: "submitted", instanceId: Self.instanceId, channel: String(repeating: "a", count: 32),
                payload: payload
            ).encoded()
            let result = LeadFormBridge.validate(
                text, direction: .runtimeToApp, instanceId: Self.instanceId,
                channel: String(repeating: "a", count: 32)
            )
            guard case .failure = result else {
                Issue.record("expected the bridge to refuse \(payload.keys.sorted())")
                continue
            }
        }
    }

    // Scenario: Withdrawing the survey declaration disposes live surveys and leaves lead forms alone
    @Test func withdrawingTheSurveyDeclarationDisposesLiveSurveysAndLeavesLeadFormsAlone() async {
        let box = InteractiveExperienceBox()
        box.setPreferenceCollector(true)
        let survey = Harness(.preferenceCollector, box: box)
        let lead = Harness(.leadGeneration, box: box)
        survey.controller.prepare()
        lead.controller.prepare()
        box.setPreferenceCollector(false)
        await Self.waitUntil { survey.controller.state == .disposed }
        #expect(survey.controller.state == .disposed)
        #expect(lead.controller.state != .disposed)
    }

    // Scenario: A survey created after the declaration was withdrawn is disposed at once
    @Test func aSurveyCreatedAfterTheDeclarationWasWithdrawnIsDisposedAtOnce() {
        let box = InteractiveExperienceBox()
        box.setPreferenceCollector(true)
        box.setPreferenceCollector(false)
        let survey = Harness(.preferenceCollector, box: box)
        #expect(survey.controller.state == .disposed)
        survey.controller.open()
        #expect(survey.transport.loads.isEmpty)
        let lead = Harness(.leadGeneration, box: box)
        #expect(lead.controller.state != .disposed)
    }

    // Scenario: Repeated open and a tap before preparation ends reuse the same survey page
    @Test func repeatedOpenAndATapBeforePreparationEndsReuseTheSameSurveyPage() {
        let h = Harness(.preferenceCollector)
        h.controller.open()
        h.controller.open()
        #expect(h.controller.state == .preparing)
        h.runtime("bridge_ready", ["runtimeVersion": .string("1.0.0"), "bridgeVersion": .string("1")])
        h.runtime("prepared", ["preparedVersionId": .string("form_version_01KG000000000000000000V002")])
        h.controller.open()
        h.surveyActivated()
        #expect(h.transport.loads.count == 1)
        #expect(h.sentTypes.filter { $0 == "activate" }.count == 1)
        #expect(h.controller.state == .readyToShow)
    }
}
