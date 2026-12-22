@_spi(Testing) @testable import AdMoai
import Foundation
import Testing

/// The scenarios of `Sources/AdMoai/SaveToWallet.feature`, one test per scenario.
struct SaveToWalletTests {
    private final class Provider: LeadFormValueProvider {
        let availableKeys: Set<StandardAttributeKey> = [.email]
    }

    private func makeSDK(secureFormView: Bool = true) -> AdMoai {
        let sdk = AdMoai(config: SDKConfig(baseUrl: "https://api.mock.admoai.com", apiVersion: "2025-11-01"))
        sdk.interactiveExperienceBox.platformSupportsSecureFormView = secureFormView
        return sdk
    }

    /// The declaration as it travels, or nil when the request carries none.
    private func declared(_ sdk: AdMoai) throws -> NSDictionary? {
        let request = sdk.createRequestBuilder().addPlacement(key: "home").build()
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any]
        return (body?["interactiveExperience"] as? [String: Any]).map(NSDictionary.init(dictionary:))
    }

    private func declaration(keys: [String] = [], types: [String]? = nil) -> NSDictionary {
        var expected: [String: Any] = ["supported": true, "availableAttributeKeys": keys]
        expected["supportedTypes"] = types
        return NSDictionary(dictionary: expected)
    }

    @Test func upgradingAloneDeclaresNothing() throws {
        let sdk = makeSDK()
        #expect(try declared(sdk) == nil)
        #expect(!sdk.saveToWalletEnabled)
    }

    @Test func anAppThatDeclaredOnlySaveToWalletListsItAloneAndHoldsNoValues() throws {
        let sdk = makeSDK()
        let copy = sdk
        sdk.enableSaveToWallet()
        #expect(try declared(copy) == declaration(types: ["save_to_wallet"]))
        #expect(copy.saveToWalletEnabled)
        #expect(!sdk.interactiveExperiencesEnabled)
        #expect(!sdk.preferenceCollectorEnabled)
    }

    @Test func aPlatformWithoutASecureFormViewStillDeclaresSaveToWallet() throws {
        let sdk = makeSDK(secureFormView: false)
        sdk.enableInteractiveExperiences(valueProvider: Provider())
        sdk.enablePreferenceCollector()
        sdk.enableSaveToWallet()
        #expect(try declared(sdk) == declaration(types: ["save_to_wallet"]))
        #expect(sdk.saveToWalletEnabled)
    }

    @Test func anAppThatAlsoShowsLeadFormsKeepsReceivingThem() throws {
        let sdk = makeSDK()
        sdk.enableSaveToWallet()
        sdk.enableInteractiveExperiences(valueProvider: Provider())
        #expect(try declared(sdk) == declaration(keys: ["email"], types: ["lead_generation", "save_to_wallet"]))
    }

    @Test func anAppThatDeclaredEverythingListsEverything() throws {
        let sdk = makeSDK()
        sdk.enableSaveToWallet()
        sdk.enablePreferenceCollector()
        sdk.enableInteractiveExperiences(valueProvider: Provider())
        #expect(try declared(sdk) == declaration(
            keys: ["email"], types: ["lead_generation", "preference_collector", "save_to_wallet"]
        ))
    }

    @Test func withdrawingTheDeclarationReturnsToTheLeadFormRequest() throws {
        let sdk = makeSDK()
        sdk.enableInteractiveExperiences(valueProvider: Provider())
        sdk.enableSaveToWallet()
        sdk.disableSaveToWallet()
        #expect(try declared(sdk) == declaration(keys: ["email"]))
        #expect(!sdk.saveToWalletEnabled)
    }

    @Test func theTapsLinkReachesTheAppWhole() throws {
        let link = "https://acme.api.admoai.com/v1/wallet/save#t=ws1.eyJhIjoxfQ.c2ln_-X"
        let body = """
        [{"placement": "home", "creatives": [{
          "contents": [{"key": "destination_url", "value": "\(link)", "type": "url"}],
          "advertiser": {"id": "a"}, "tracking": {},
          "template": {"key": "save_to_wallet", "style": "default"},
          "metadata": {"adId": "a", "creativeId": "c", "templateId": "t", "placementId": "p", "priority": "standard",
                       "effectiveStandardFormatKey": "save_to_wallet"}
        }]}]
        """
        let response = try JSONDecoder().decode(DecisionResponse.self, from: Data(body.utf8))
        let creative = try #require(response.first?.creatives?.first)
        let read = try #require(creative.contents.getContent(key: "destination_url")?.value.description)
        #expect(read == link)
        #expect(URL(string: read)?.absoluteString == link)
        #expect(creative.metadata?.effectiveStandardFormatKey == "save_to_wallet")
        #expect(creative.formExperience == nil)
        #expect(creative.interactiveExperience == nil)
    }
}
