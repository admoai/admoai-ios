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
// Scenario: The UIKit listing (the survey host) compiles only where UIKit and SafariServices exist.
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

    #if canImport(UIKit) && canImport(SafariServices)
        /// Opens a served survey full screen. Close, expiry and a final failure all end in `dispose()`.
        @MainActor
        final class SurveyHost: LeadFormControllerDelegate {
            private let sdk: AdMoai
            private weak var presenter: UIViewController?
            private var controller: LeadFormController?

            init(sdk: AdMoai, presenter: UIViewController) {
                self.sdk = sdk
                self.presenter = presenter
            }

            /// Call it when a creative is chosen. False: do not show this creative.
            func prepare(_ creative: Creative) -> Bool {
                guard creative.formExperience != nil,
                      let controller = sdk.makeFormController(for: creative, presentation: .fullScreen) else {
                    return false                             // never shown: see step 2
                }
                controller.delegate = self
                self.controller = controller
                controller.prepare()
                return true
            }

            /// Call it when the creative is on screen.
            func creativeDidAppear(_ creative: Creative) {
                sdk.fireImpression(tracking: creative.tracking)
            }

            func creativeTapped(_ creative: Creative) {
                guard let controller, presenter?.presentedViewController == nil else { return }
                controller.open()                            // first: so a tap at the deadline fires no click
                switch controller.state {
                case .expired, .disposed, .failed(_, retryable: false):
                    controller.dispose()
                    return                                   // remove the ad or request a new one; no click
                default:
                    break
                }
                sdk.fireClick(tracking: creative.tracking)   // once
                presenter?.present(controller.formViewController, animated: true)
            }

            // MARK: LeadFormControllerDelegate

            func leadFormController(_ controller: LeadFormController, didChange state: LeadFormState) {
                switch state {
                case .submitted:
                    if let receipt = state.responseId {
                        print("survey \(receipt)")
                    }
                case .failed(_, retryable: false), .expired:
                    controller.dispose()
                case .disposed:                              // closed by you or by the SDK
                    presenter?.dismiss(animated: true)
                    self.controller = nil
                    hideCreative()                           // or request a new ad
                default:
                    break
                }
            }

            func leadFormControllerDidRequestClose(_ controller: LeadFormController) {
                controller.dispose()                         // the survey's Close or "Not now"
            }

            func leadFormController(_ controller: LeadFormController, openExternalURL url: URL, purpose: LeadFormLinkPurpose) {
                // Never inside the survey. Present it from the survey, which is on screen.
                (presenter?.presentedViewController ?? presenter)?.present(SFSafariViewController(url: url), animated: true)
            }

            private func hideCreative() {}                   // your own UI
        }
    #endif
    // swiftformat:enable all
    // SURVEY-README-END
}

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
