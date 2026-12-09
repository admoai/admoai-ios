@_spi(Testing) @testable import AdMoai
import Foundation
import Testing

/// The scenarios of `Sources/AdMoai/FormExperience.feature`, one test per scenario, run against
/// the contract pack vendored in `Fixtures/interactive-experience/`.
struct FormExperienceTests {
    private static let config = SDKConfig(baseUrl: "https://api.mock.admoai.com", apiVersion: "2025-11-01")
    private static let secretToken = "tok_SECRET_SURVEY_456"

    /// An SDK on a platform that can show the secure form view (the macOS test host cannot).
    private static func capableSDK() -> AdMoai {
        let sdk = AdMoai(config: config)
        sdk.interactiveExperienceBox.platformSupportsSecureFormView = true
        return sdk
    }

    private final class Provider: LeadFormValueProvider {
        let availableKeys: Set<StandardAttributeKey>
        init(_ keys: Set<StandardAttributeKey>) {
            availableKeys = keys
        }
    }

    // MARK: - Fixtures

    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/interactive-experience")

    private func fixtureObject(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent(path))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func leadDescriptor() throws -> [String: Any] {
        try #require(try fixtureObject("decision/creative-descriptor.json")["interactiveExperience"] as? [String: Any])
    }

    /// The contract's survey descriptor: the lead keys minus `prefillAttributeKeys` (PC-BR-138).
    private func surveyDescriptor(with changes: [String: Any?] = [:]) throws -> [String: Any] {
        var object = try #require(
            try fixtureObject("decision/creative-descriptor-preference-collector.json")["interactiveExperience"]
                as? [String: Any]
        )
        #expect(object.keys.contains("prefillAttributeKeys") == false)
        for (key, value) in changes {
            if let value {
                object[key] = value
            } else {
                object.removeValue(forKey: key)
            }
        }
        return object
    }

    // MARK: - Request helpers

    private func build(_ sdk: AdMoai) -> DecisionRequest {
        sdk.createRequestBuilder().addPlacement(key: "ride_summary_banner").build()
    }

    private func root(_ request: DecisionRequest) throws -> [String: Any] {
        let data = try JSONEncoder().encode(request)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func extensionJSON(_ request: DecisionRequest) throws -> [String: Any]? {
        try root(request)["interactiveExperience"] as? [String: Any]
    }

    private func sameJSON(_ a: [String: Any]?, _ b: [String: Any]?) -> Bool {
        guard let a, let b else { return false }
        return NSDictionary(dictionary: a).isEqual(to: b)
    }

    // MARK: - Response helpers

    private func jsonString(_ object: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.fragmentsAllowed, .sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    private func creative(_ id: String, experience: Any? = nil, rawExperience: String? = nil) throws -> String {
        var fields = """
        "contents": [{"key": "title", "value": "Hi \(id)", "type": "string"}],
        "advertiser": {"id": "adv-\(id)"},
        "tracking": {},
        "metadata": {"adId": "ad-\(id)", "creativeId": "\(id)", "templateId": "t", "placementId": "p", "priority": "standard"}
        """
        if let rawExperience {
            fields += ", \"interactiveExperience\": \(rawExperience)"
        } else if let experience {
            try fields += ", \"interactiveExperience\": \(jsonString(experience))"
        }
        return "{\(fields)}"
    }

    /// One placement with a sibling on each side of the creative under test.
    private func decodeAmongSiblings(_ middle: String) throws -> [Creative] {
        let body = try "[{\"placement\": \"slot\", \"creatives\": [\(creative("a")),\(middle),\(creative("c"))]}]"
        let response = try JSONDecoder().decode(DecisionResponse.self, from: Data(body.utf8))
        let creatives = try #require(response.first?.creatives)
        #expect(creatives.count == 3)
        for sibling in [creatives[0], creatives[2]] {
            #expect(sibling.formExperience == nil)
            #expect(sibling.interactiveExperience == nil)
            #expect(sibling.contents.first?.key == "title")
        }
        #expect(creatives[0].advertiser.id == "adv-a")
        #expect(creatives[2].advertiser.id == "adv-c")
        return creatives
    }

    // MARK: - Declaration

    @Test func upgradingAloneDeclaresNoSurveys() throws {
        let sdk = Self.capableSDK()
        #expect(try root(build(sdk)).keys.contains("interactiveExperience") == false)
        #expect(sdk.preferenceCollectorEnabled == false)
    }

    @Test func anAppThatOptedInToLeadFormsOnlySendsExactlyWhatItSentBefore() throws {
        let sdk = Self.capableSDK()
        sdk.enableInteractiveExperiences(valueProvider: Provider([.email, .fullName, .phone]))

        let request = build(sdk)
        let expected =
            try fixtureObject("decision/request-supported-with-keys.json")["interactiveExperience"] as? [String: Any]
        #expect(try sameJSON(extensionJSON(request), expected))
        #expect(request.interactiveExperience?.supportedTypes == nil)
        // Byte for byte: the encoded object is today's, key for key.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let bytes = try String(decoding: encoder.encode(#require(request.interactiveExperience)), as: UTF8.self)
        #expect(bytes == #"{"availableAttributeKeys":["fullName","email","phone"],"supported":true}"#)
    }

    @Test func anAppThatDeclaredSurveysOnlyListsSurveysAndHoldsNoValues() throws {
        let sdk = Self.capableSDK()
        sdk.enablePreferenceCollector()

        let json = try extensionJSON(build(sdk))
        #expect(sameJSON(json, [
            "supported": true,
            "availableAttributeKeys": [String](),
            "supportedTypes": ["preference_collector"],
        ]))
        #expect(sdk.preferenceCollectorEnabled == true)
        #expect(sdk.interactiveExperiencesEnabled == false)
    }

    @Test func theRequestOfAnAppThatDeclaredSurveysOnlyIsTheContracts() throws {
        let sdk = Self.capableSDK()
        sdk.enablePreferenceCollector()

        // The fixture is the engine's whole body; its declaration is what the SDK sends.
        let expected = try fixtureObject("decision/request-types-survey-only.json")
        let built = try root(build(sdk))
        #expect(sameJSON(built["interactiveExperience"] as? [String: Any],
                         expected["interactiveExperience"] as? [String: Any]))
    }

    @Test func anAppThatDeclaredBothListsLeadFormsFirstThenSurveys() throws {
        let sdk = Self.capableSDK()
        sdk.enableInteractiveExperiences(valueProvider: Provider([.email]))
        sdk.enablePreferenceCollector()

        let json = try extensionJSON(build(sdk))
        #expect(sameJSON(json, [
            "supported": true,
            "availableAttributeKeys": ["email"],
            "supportedTypes": ["lead_generation", "preference_collector"],
        ]))
    }

    @Test func withdrawingTheSurveyDeclarationReturnsToTheLeadFormRequest() throws {
        let sdk = Self.capableSDK()
        sdk.enableInteractiveExperiences(valueProvider: Provider([.email]))
        sdk.enablePreferenceCollector()
        sdk.disablePreferenceCollector()

        let json = try #require(try extensionJSON(build(sdk)))
        #expect(json.keys.contains("supportedTypes") == false)
        #expect(sdk.preferenceCollectorEnabled == false)

        // With no lead opt-in either, nothing is declared at all.
        sdk.disableInteractiveExperiences()
        #expect(try root(build(sdk)).keys.contains("interactiveExperience") == false)
    }

    @Test func aPlatformWithoutASecureFormViewDeclaresNoSurveys() throws {
        let sdk = Self.capableSDK()
        sdk.interactiveExperienceBox.platformSupportsSecureFormView = false
        sdk.enablePreferenceCollector()

        #expect(try root(build(sdk)).keys.contains("interactiveExperience") == false)
        #expect(sdk.preferenceCollectorEnabled == false)
        #expect(sdk.interactiveExperienceBox.isEnabled(for: .preferenceCollector) == false)
    }

    @Test func everyCopyOfTheSDKSharesTheSurveyDeclaration() {
        let sdk = Self.capableSDK()
        let copy = sdk
        sdk.enablePreferenceCollector()

        #expect(copy.preferenceCollectorEnabled == true)
        #expect(build(copy).interactiveExperience?.supportedTypes == [.preferenceCollector])
        #expect(copy.interactiveExperienceBox.isEnabled(for: .preferenceCollector) == true)
        #expect(copy.interactiveExperienceBox.isEnabled(for: .leadGeneration) == false)
        #expect(copy.interactiveExperienceBox.isEnabled(for: FormExperienceType(rawValue: "quiz")) == false)
    }

    // MARK: - Descriptor

    @Test func aSurveyDescriptorIsAFormExperienceAndTheExistingEnumStillReadsItAsUnsupported() throws {
        let creatives = try decodeAmongSiblings(creative("b", experience: surveyDescriptor()))
        let form = try #require(creatives[1].formExperience)

        #expect(form.type == .preferenceCollector)
        #expect(form.formId == "form_01KG000000000000000000F101")
        #expect(form.preparedVersionId == "form_version_01KG000000000000000000V101")
        #expect(form.formInstanceId == "form_instance_01KG000000000000000000N001")
        #expect(form.expiresAt == Date(timeIntervalSince1970: 1_794_496_500))
        #expect(form.prefillAttributeKeys.isEmpty)
        #expect(form.launchUrlForTesting.absoluteString
            == "https://api.tenant.example.invalid/interactive-experiences/runtime/index.html")
        #expect(creatives[1].interactiveExperience == .unsupported(type: "preference_collector"))
        #expect(creatives[1].advertiser.id == "adv-b")

        // A survey descriptor that still carries prefill keys never hands them to a survey.
        let withKeys = try decodeAmongSiblings(creative(
            "b", experience: surveyDescriptor(with: ["prefillAttributeKeys": ["email"]])
        ))
        #expect(withKeys[1].formExperience?.prefillAttributeKeys == [])
    }

    @Test func aLeadGenerationDescriptorIsAlsoAFormExperienceAndTheExistingEnumIsUnchanged() throws {
        let creatives = try decodeAmongSiblings(creative("b", experience: leadDescriptor()))
        let form = try #require(creatives[1].formExperience)
        guard case let .leadGeneration(lead) = creatives[1].interactiveExperience else {
            Issue.record("expected the Lead Generation case")
            return
        }

        #expect(form.type == .leadGeneration)
        #expect(form.formId == lead.formId)
        #expect(form.preparedVersionId == lead.preparedVersionId)
        #expect(form.formInstanceId == lead.formInstanceId)
        #expect(form.expiresAt == lead.expiresAt)
        #expect(form.prefillAttributeKeys == [.fullName, .email])
        #expect(form.prefillAttributeKeys == lead.prefillAttributeKeys)
        #expect(form.launchUrlForTesting == lead.launchUrlForTesting)
    }

    @Test func anUnknownOrMalformedDescriptorGivesNoFormExperienceAndNeverBreaksTheResponse() throws {
        let cases: [(name: String, middle: String, enumType: String?)] = try [
            ("unknown type", creative("b", experience: ["type": "quiz", "questions": [1, 2]]), "quiz"),
            ("no formId", creative("b", experience: surveyDescriptor(with: ["formId": nil])), "preference_collector"),
            ("http launch", creative("b", experience: surveyDescriptor(
                with: ["launchUrl": "http://api.tenant.example.invalid/x"]
            )), "preference_collector"),
            ("not an object", creative("b", rawExperience: "[1,2]"), nil),
            ("no type", creative("b", experience: surveyDescriptor(with: ["type": nil])), nil),
        ]
        for item in cases {
            let creatives = try decodeAmongSiblings(item.middle)
            #expect(creatives[1].formExperience == nil, "\(item.name)")
            #expect(creatives[1].interactiveExperience == .unsupported(type: item.enumType), "\(item.name)")
            #expect(creatives[1].advertiser.id == "adv-b", "\(item.name)")
        }
    }

    @Test func theFormTypeIsOpenSoANewTypeNeverBreaksAnAppsSwitch() throws {
        let quiz = FormExperienceType(rawValue: "quiz")
        #expect(quiz != .leadGeneration)
        #expect(quiz != .preferenceCollector)
        #expect(FormExperienceType.leadGeneration.rawValue == "lead_generation")
        #expect(FormExperienceType.preferenceCollector.rawValue == "preference_collector")
        let encoded = try JSONEncoder().encode([quiz, .preferenceCollector])
        #expect(String(decoding: encoded, as: UTF8.self) == #"["quiz","preference_collector"]"#)
        #expect(try JSONDecoder().decode(FormExperienceType.self, from: Data(#""quiz""#.utf8)) == quiz)

        // What an app writes: a switch with a default compiles today and after any new type.
        func label(_ type: FormExperienceType) -> String {
            switch type {
            case .leadGeneration: "lead form"
            case .preferenceCollector: "survey"
            default: "unknown"
            }
        }
        #expect(label(quiz) == "unknown")
        #expect(label(.preferenceCollector) == "survey")
    }

    @Test func thePreparationTokenNeverAppearsInDebugOutput() throws {
        let object = try surveyDescriptor(with: ["preparationToken": Self.secretToken])
        let creatives = try decodeAmongSiblings(creative("b", experience: object))
        let form = try #require(creatives[1].formExperience)

        var dumped = ""
        dump(form, to: &dumped)
        dump(creatives[1], to: &dumped)
        var printed = ""
        print(form, creatives[1], to: &printed)
        let outputs = [
            String(describing: form), String(reflecting: form),
            String(describing: creatives[1]), String(reflecting: creatives[1]),
            dumped, printed,
        ]
        for output in outputs {
            #expect(output.contains(Self.secretToken) == false, "token leaked: \(output)")
        }
        #expect(String(describing: form).contains("form_instance_01KG000000000000000000N001"))
        #expect(String(describing: form).contains("preference_collector"))
    }
}
