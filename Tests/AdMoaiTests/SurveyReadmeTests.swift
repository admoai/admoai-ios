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
// Scenario: The standalone survey-only listing (`SurveyAd`) compiles as in the README, only where UIKit and
//   SafariServices exist.
// Scenario: README "Journey surveys": the Journey screen predicate and the next-screen request compile as in the README.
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

#if canImport(UIKit) && canImport(SafariServices)
    // The standalone survey-only listing of README "Step 3: the controller".
    // SURVEY-README-BEGIN
    // swiftformat:disable all
    @MainActor
    final class SurveyAd: NSObject, LeadFormControllerDelegate {
        private let sdk: AdMoai
        private let container: UIView
        private weak var presenter: UIViewController?
        private var controller: LeadFormController?
        private var creative: Creative?
        private var surveyViews: [UIView] = []
        private var opened = false                             // the survey is on screen
        private var clicked = false                            // one click per ad, reopens included

        init(sdk: AdMoai, container: UIView, presenter: UIViewController) {
            self.sdk = sdk
            self.container = container
            self.presenter = presenter
        }

        /// Shows `creative` and returns true, or returns false: then do not show it.
        func show(_ creative: Creative) -> Bool {
            guard creative.formExperience?.type == .preferenceCollector,
                  let controller = sdk.makeFormController(for: creative, presentation: .inline) else {
                return false                                   // not a survey, not declared, or no secure form view
            }
            controller.delegate = self
            self.controller = controller
            self.creative = creative
            opened = false
            clicked = false
            render(creative)
            sdk.fireImpression(tracking: creative.tracking)
            controller.prepare()                               // optional: warms the survey while the creative is on screen
            return true
        }

        /// The viewer tapped the creative: opens the survey, or reopens it after a close.
        func tapped() {
            guard let controller, let creative, !opened else { return }   // one open at a time
            controller.open()                                  // first: it can end the survey at once
            switch controller.state {
            case .expired, .disposed, .failed(_, retryable: false):
                end()                                          // no click for a survey that cannot open
                return
            default:
                break
            }
            opened = true
            if !clicked {                                      // reopening the same ad is not a new click
                clicked = true
                sdk.fireClick(tracking: creative.tracking)
            }
            let form = controller.formView
            form.frame = container.bounds
            form.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            let closeButton = UIButton(type: .close, primaryAction: UIAction { [weak self] _ in self?.closeSurvey() })
            closeButton.frame = CGRect(x: container.bounds.width - 44, y: 0, width: 44, height: 44)
            closeButton.autoresizingMask = [.flexibleLeftMargin, .flexibleBottomMargin]
            surveyViews = [form, closeButton]                  // inline: the survey draws no Close on its middle steps
            surveyViews.forEach { container.addSubview($0) }
            showLoading(true)
        }

        func leadFormController(_ controller: LeadFormController, didChange state: LeadFormState) {
            guard controller === self.controller else { return }   // a controller this ad already let go
            switch state {
            case .visible:
                showLoading(false)
            case .submitted:
                print("survey \(state.responseId ?? "")")      // the receipt; never fire an event for it
            case .failed(_, retryable: true):
                if opened {                                    // before the tap, the next tap retries it
                    showRetryOffer(retry: { controller.retry() }, close: { [weak self] in self?.closeSurvey() })
                }
            case .failed, .expired, .disposed:
                end()                                          // a reopen past the session ends here too
            default:
                break
            }
        }

        func leadFormControllerDidRequestClose(_ controller: LeadFormController) {
            closeSurvey()                                      // closed halfway or unanswered: the same to your app
        }

        func leadFormController(_ controller: LeadFormController, openExternalURL url: URL, purpose: LeadFormLinkPurpose) {
            presenter?.present(SFSafariViewController(url: url), animated: true)   // .privacyPolicy or .websiteCta
        }

        /// The viewer closed the survey. The creative stays, and its next tap reopens the survey with the
        /// answers saved so far: a disposed controller never opens again, so a new one takes its place.
        private func closeSurvey() {
            guard let closing = controller, let creative else { return }
            controller = nil
            opened = false
            closing.dispose()                                  // removes the form's view
            surveyViews.forEach { $0.removeFromSuperview() }
            surveyViews = []
            guard let next = sdk.makeFormController(for: creative, presentation: .inline) else {
                return end()                                   // surveys withdrawn, or the user changed
            }
            next.delegate = self
            controller = next
        }

        /// The survey can no longer open: remove the ad.
        private func end() {
            guard creative != nil else { return }              // already ended
            let ending = controller
            controller = nil
            creative = nil
            opened = false
            ending?.dispose()
            surveyViews.forEach { $0.removeFromSuperview() }
            surveyViews = []
            hide()                                             // then request a new ad
        }

        private func render(_ creative: Creative) {}          // your creative UI
        private func showLoading(_ visible: Bool) {}           // your loading UI, over the form's view
        private func showRetryOffer(retry: @escaping () -> Void, close: @escaping () -> Void) {}
        private func hide() {}                                 // remove the ad from your screen
    }
    // swiftformat:enable all
    // SURVEY-README-END
#endif

/// README "Journey surveys": the Journey screen listing, as in the README.
struct JourneySurveyReadmeListing {
    // SURVEY-README-BEGIN
    // swiftformat:disable all
    /// A Journey screen that is a survey: open it like any survey, with a new controller per serve.
    func isJourneySurvey(_ creative: Creative) -> Bool {
        creative.isJourneyAd && creative.formExperience?.type == .preferenceCollector
    }

    /// The next screen of the viewer's Journey on `placement`. Call it with the same session every time;
    /// the stage after a survey comes on the next request, whatever the viewer did with the survey.
    func nextJourneyScreen(_ sdk: AdMoai, placement: String) async throws -> Creative? {
        let request = sdk.createRequestBuilder()           // inherits the session's sticky sessionId
            .addPlacement(key: placement)
            .setJourneyOpt(.optIn)
            .build()
        return try await sdk.requestAds(request).body.data?.first?.creatives?.first
    }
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
