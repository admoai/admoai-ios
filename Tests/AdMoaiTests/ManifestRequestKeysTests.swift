import AdMoai
import Foundation
import ManifestExpectations
import Testing

struct ManifestRequestKeysTests {
    @Test
    func testKnownRequestKeysPass() {
        let request: [String: Any] = [
            "placements": [], "custom": [], "session": "x", "journeyOpt": "in",
            "apiVersion": "none", "distance": [:], "device": [:],
        ]
        #expect(ManifestRequestKeys.unknownRequestKeys(in: request).isEmpty)
        #expect(ManifestRequestKeys.unknownDeviceKeys(in: ["carrier": "x", "category": "phone"]).isEmpty)
    }

    @Test
    func testAcceptLanguageIsExecutedForALanguageCode() {
        #expect(ManifestRequestKeys.unknownRequestKeys(in: ["placements": [], "acceptLanguage": "fr"]).isEmpty)
        #expect(ManifestRequestKeys.acceptLanguageRefusal(in: ["acceptLanguage": "fr"]) == nil)
        #expect(ManifestRequestKeys.acceptLanguageRefusal(in: ["acceptLanguage": "pt-BR"]) == nil)
        #expect(ManifestRequestKeys.acceptLanguageRefusal(in: ["placements": []]) == nil)
    }

    @Test
    func testAcceptLanguageWithNoLanguageOrNotACodeIsRefused() throws {
        // "omit" (send no language) has no single outcome across the SDKs: iOS sends the system's.
        let omit = try #require(ManifestRequestKeys.acceptLanguageRefusal(in: ["acceptLanguage": "omit"]))
        #expect(omit.contains("cannot send a request with no language"))
        #expect(ManifestRequestKeys.acceptLanguageRefusal(in: ["acceptLanguage": ""]) != nil)
        #expect(ManifestRequestKeys.acceptLanguageRefusal(in: ["acceptLanguage": NSNull()]) != nil)
        #expect(ManifestRequestKeys.acceptLanguageRefusal(in: ["acceptLanguage": "fr, en;q=0.5"]) != nil)
    }

    @Test
    func testUnknownRequestKeyIsReported() {
        let request: [String: Any] = ["placements": [], "zeta": 1, "alpha": 2]
        #expect(ManifestRequestKeys.unknownRequestKeys(in: request) == ["alpha", "zeta"])
    }

    @Test
    func testUnknownDeviceKeyIsReported() {
        #expect(ManifestRequestKeys.unknownDeviceKeys(in: ["carrier": "x", "model": "y"]) == ["model"])
    }

    @Test
    func testInteractiveExperienceKeysAreRecognisedAndUnknownOnesReported() {
        #expect(ManifestRequestKeys.request.contains("interactiveExperience"))
        #expect(ManifestRequestKeys.unknownInteractiveExperienceKeys(
            in: ["supported": true, "availableAttributeKeys": [], "zeta": 1]
        ) == ["zeta"])
    }

    @Test
    func testInteractiveExperienceRefusalWhenNotASupportDeclaration() {
        // `supported: false` is an app that never opted in: the runner executes it by not opting in.
        #expect(ManifestRequestKeys.interactiveExperienceRefusal(
            in: ["supported": false, "availableAttributeKeys": ["email"]]
        ) == nil)
        #expect(ManifestRequestKeys.interactiveExperienceRefusal(
            in: ["supported": "yes", "availableAttributeKeys": []]
        ) != nil)
        #expect(ManifestRequestKeys.interactiveExperienceRefusal(in: ["availableAttributeKeys": []]) != nil)
        // schemaVersion 10: a non-empty list of distinct known types is declared per type.
        for types in [
            ["save_to_wallet"],
            ["preference_collector"],
            ["lead_generation", "preference_collector"],
            ["lead_generation"],
        ] {
            #expect(ManifestRequestKeys.interactiveExperienceRefusal(
                in: ["supported": true, "availableAttributeKeys": [], "supportedTypes": types]
            ) == nil)
        }
        for types: Any in [[String](), ["quiz"], ["preference_collector", "preference_collector"], "x", NSNull()] {
            #expect(ManifestRequestKeys.interactiveExperienceRefusal(
                in: ["supported": true, "availableAttributeKeys": [], "supportedTypes": types]
            ) != nil)
        }
        #expect(ManifestRequestKeys.interactiveExperienceRefusal(
            in: ["supported": true, "availableAttributeKeys": ["email", "homeAddress"]]
        ) != nil)
        #expect(ManifestRequestKeys.interactiveExperienceRefusal(
            in: ["supported": true, "availableAttributeKeys": ["fullName", "email", "phone"]]
        ) == nil)
        #expect(ManifestRequestKeys.interactiveExperienceRefusal(
            in: ["supported": true, "availableAttributeKeys": []]
        ) == nil)
    }

    @Test
    func testDeviceCategoryAllowlistIsExact() {
        // Pinned to the SDK's own enum, so a new DeviceCategory case cannot leave the runner behind.
        #expect(ManifestRequestKeys.deviceCategories == Set(DeviceCategory.allCases.map(\.rawValue)))
    }

    private struct Holder: Decodable { let value: ManifestCustomValue }

    private func decode(_ json: String) throws -> ManifestCustomValue {
        try JSONDecoder().decode(Holder.self, from: Data("{\"value\":\(json)}".utf8)).value
    }

    @Test
    func testCustomValueDecodesStringAndList() throws {
        #expect(try decode("\"x\"") == .string("x"))
        #expect(try decode("[\"a\",\"b\"]") == .strings(["a", "b"]))
    }

    @Test
    func testCustomValueRejectsOtherShapes() {
        #expect(throws: DecodingError.self) { try decode("1") }
        #expect(throws: DecodingError.self) { try decode("{\"a\":1}") }
    }

    /// A request whose `acceptLanguage` is not a string still decodes, so the manifest loads and
    /// the other scenarios run; the raw check then refuses that one scenario by its id.
    @Test
    func testAcceptLanguageOfTheWrongTypeIsRefusedInItsScenarioNotAtLoad() throws {
        struct Request: Decodable { var acceptLanguage: ManifestLanguage? }
        struct Scenario: Decodable { let id: String; let request: Request }
        let json = Data(#"""
        [{"id": "LARR", "request": {"acceptLanguage": ["fr"]}},
         {"id": "LNUM", "request": {"acceptLanguage": 3}},
         {"id": "LFR", "request": {"acceptLanguage": "fr"}},
         {"id": "LABS", "request": {}}]
        """#.utf8)
        let scenarios = try JSONDecoder().decode([Scenario].self, from: json)
        #expect(scenarios.map(\.id) == ["LARR", "LNUM", "LFR", "LABS"])
        #expect(scenarios[0].request.acceptLanguage?.code == nil)
        #expect(scenarios[2].request.acceptLanguage?.code == "fr")
        #expect(scenarios[3].request.acceptLanguage == nil)

        let raw = try #require(try JSONSerialization.jsonObject(with: json) as? [[String: Any]])
        let refused = raw.filter { entry in
            ManifestRequestKeys.acceptLanguageRefusal(in: entry["request"] as? [String: Any] ?? [:]) != nil
        }.compactMap { $0["id"] as? String }
        #expect(refused == ["LARR", "LNUM"])
    }
}
