import AdMoai
import Foundation
import Testing
#if canImport(UIKit) && canImport(SafariServices)
    import SafariServices
#endif
#if canImport(UIKit)
    import UIKit
#endif

// Feature: Every example of the README's "Preference Collector surveys" section compiles
//   As a publisher copying a survey example from the README
//   I want it to compile against the shipped SDK
//   So that a README edit that nobody compiled never reaches me
//
// Scenario: README "Preference Collector surveys" Steps 1 to 3: the Swift listings as in the README,
//   without their import lines, between `SURVEY-README-BEGIN` and `SURVEY-README-END`.
//   `ReadmeListingTests` compares them with the README, so the two cannot drift.
// Scenario: The two UIKit listings (the survey branch of the Quick start's `loadAd`, and the `.submitted` case)
//   compile inside a test-only scaffold standing for the Quick start's `LeadFormHost`, only where UIKit exists.
struct SurveyReadmeListing {
    // SURVEY-README-BEGIN
    // swiftformat:disable all

    /// Surveys only: no value provider, no Lead Generation opt-in.
    func makeSurveyAds() -> AdMoai {
        let sdk = AdMoai(config: SDKConfig(baseUrl: "https://api.admoai.com", apiVersion: "2025-11-01"))
        sdk.enablePreferenceCollector()
        // False on a device that cannot host the form: no survey will be served.
        if !sdk.preferenceCollectorEnabled {
            print("This device cannot host surveys")
        }
        return sdk
    }

    func isSurvey(_ creative: Creative) -> Bool {
        creative.formExperience?.type == .preferenceCollector
    }

    /// False for a creative whose form this SDK cannot open: do not show it.
    func canShow(_ creative: Creative) -> Bool {
        creative.interactiveExperience == nil || creative.formExperience != nil
    }

    // swiftformat:enable all
    // SURVEY-README-END
}

#if canImport(UIKit)
    /// Test-only stand-in for the Quick start's `LeadFormHost`: the members the survey snippets use.
    /// The snippets are the README's, verbatim, between their own markers.
    @MainActor
    final class SurveyLeadFormHostScaffold: LeadFormControllerDelegate {
        final class Ads {
            let sdk = AdMoai(config: SDKConfig(baseUrl: "https://api.admoai.com", apiVersion: "2025-11-01"))
            var userGeneration = 0
        }

        private let ads = Ads()
        private var creative: Creative?
        private var controller: LeadFormController?
        private var creativeUserGeneration = 0

        private func render(_ creative: Creative) {}
        private func hideCreative() {}

        func loadAd(fullScreen: Bool) async throws {
            let generation = ads.userGeneration
            let request = ads.sdk.createRequestBuilder()
                .addPlacement(key: "home", format: .native)
                .build()
            let response = try await ads.sdk.requestAds(request)
            guard let creative = response.body.data?.first?.creatives?.first else { return }

            // SURVEY-README-BEGIN
            // swiftformat:disable all
            if creative.formExperience != nil {
                let presentation: LeadFormPresentation = fullScreen ? .fullScreen : .inline
                guard let controller = ads.sdk.makeFormController(for: creative, presentation: presentation) else {
                    return                                   // not declared, or no secure form view: do not show it
                }
                controller.delegate = self
                self.controller = controller
                self.creative = creative
                creativeUserGeneration = generation
                render(creative)
                controller.prepare()                         // optional: warms the survey while the creative is on screen
                return
            }
            // swiftformat:enable all
            // SURVEY-README-END
        }

        func leadFormController(_ controller: LeadFormController, didChange state: LeadFormState) {
            switch state {
            // SURVEY-README-BEGIN
            // swiftformat:disable all
            case .submitted:
                if let receipt = state.responseId {
                    print("survey \(receipt)")
                }
            // swiftformat:enable all
            // SURVEY-README-END
            default:
                break
            }
        }

        func leadFormControllerDidRequestClose(_ controller: LeadFormController) {
            controller.dispose()
        }

        func leadFormController(
            _ controller: LeadFormController,
            openExternalURL url: URL,
            purpose: LeadFormLinkPurpose
        ) {}
    }
#endif

struct SurveyReadmeTests {
    // Scenario: A device that cannot host the form reports surveys as not enabled.
    @Test func surveysReadBackAsEnabledOnlyWhereTheFormCanOpen() {
        let sdk = SurveyReadmeListing().makeSurveyAds()
        #if canImport(UIKit)
            #expect(sdk.preferenceCollectorEnabled)
        #else
            #expect(!sdk.preferenceCollectorEnabled)
        #endif
    }
}
