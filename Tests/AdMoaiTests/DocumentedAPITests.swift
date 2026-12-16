@testable import AdMoai
import Foundation
import Testing
#if canImport(UIKit) && canImport(SafariServices)
    import SafariServices
#endif
#if canImport(UIKit)
    import UIKit
#endif
#if canImport(UIKit) && canImport(SwiftUI)
    import SwiftUI
#endif

// Documented-API compile check
//
// Feature: Every API symbol the README shows a publisher actually exists
//   As a publisher following the README
//   I want the documented calls to compile against the shipped SDK
//   So that a documented method that does not exist fails OUR build rather than my first
//   integration
//
// This file is deliberately mostly type-checking rather than assertion: its value is that it
// **compiles**. The Android round found three builder methods documented under names that do not
// exist, a `Quick Start` calling an `initialize` overload that was never defined, and a false
// claim that tracking returns a stream. Every one of those is a compile error here.
//
// When the README gains a new documented call, add it below. The runtime assertions are
// incidental — they only keep the compiler from optimising the calls away and prove the
// documented no-op paths really are no-ops.

/// Routes through the stateless stub, not `MockURLProtocol`: this suite never inspects what was
/// sent, so it must not share capture state with the serialized `MockNetworkTests` suite.
private func docConfig(apiVersion: String? = "2025-11-01") -> SDKConfig {
    BlackHoleURLProtocol.config(
        apiVersion: apiVersion,
        defaultLanguage: "en"
    )
}

struct DocumentedAPITests {
    // MARK: - Quick Start

    // Scenario: README "Initialize the SDK" / "Configure User Settings" / "Clean Up on Logout"
    @Test
    func testQuickStartSurfaceExists() {
        var sdk = AdMoai(config: docConfig())

        sdk.setUserConfig(
            id: "user_123",
            ip: "203.0.113.1",
            timezone: TimeZone.current.identifier,
            consent: User.Consent(gdpr: true)
        )
        sdk.setDeviceConfig(model: "iPhone", os: "iOS", osVersion: "17.0")
        sdk.setAppConfig(name: "MyApp", version: "1.0.0")

        sdk.clearUserConfig()
        sdk.clearDeviceConfig()
        sdk.clearAppConfig()

        #expect(sdk.config.apiVersion == "2025-11-01")
    }

    // Scenario: README "Build and Send a Request" — every builder method the docs show
    @Test
    func testDocumentedBuilderSurfaceExists() throws {
        let sdk = AdMoai(config: docConfig())

        let request = sdk.createRequestBuilder()
            .addPlacement(key: "home", format: .native)
            .addPlacement(key: "promotions", format: .video)
            .addGeoTargeting(2_643_743)
            .addCustomTargeting(key: "category", value: "news")
            .addLocationTargeting(latitude: 40.7128, longitude: -74.006)
            .setUserId("user_123")
            .build()

        #expect(request.placements.count == 2)

        // Documented as throwing, because `minConfidence` is range-validated.
        let destination = try sdk.createRequestBuilder()
            .addPlacement(key: "home")
            .addDestinationTargeting(latitude: 40.7128, longitude: -74.006, minConfidence: 0.8)
            .build()
        #expect(destination.targeting?.destination?.isEmpty == false)
    }

    // Scenario: README "Extract Content"
    @Test
    func testDocumentedContentAccessorsExist() throws {
        let creative = try docCreative(journey: nil)
        _ = creative.contents.getContent(key: "headline")?.value.description
        #expect(creative.contents.hasContents())
        #expect(creative.contents.isType(key: "headline", type: "text"))
    }

    // MARK: - Event Tracking

    // Scenario: README "Event Tracking → Available Methods". All are documented as
    //   fire-and-forget returning Void — if any returned a value or threw, this would not compile
    //   as written.
    @available(*, deprecated) // `fireCustom` is exercised deliberately as a documented alias.
    @Test
    func testDocumentedTrackingMethodsExistAndReturnVoid() throws {
        let sdk = AdMoai(config: docConfig())
        let creative = try docCreative(journey: nil)

        let void: Void = sdk.fireImpression(tracking: creative.tracking)
        sdk.fireImpression(tracking: creative.tracking, key: "default")
        sdk.fireClick(tracking: creative.tracking)
        sdk.fireClick(tracking: creative.tracking, key: "default")
        sdk.fireVideoEvent(tracking: creative.tracking, key: "start")
        sdk.fireCustomEvent(tracking: creative.tracking, key: "companionOpened")
        sdk.fireCustom(tracking: creative.tracking, key: "companionOpened")
        sdk.fireCompletion(tracking: creative.tracking, key: "journey_complete")
        // README "Available Methods" and "Worked example 1": the key is read from the response.
        if let completion = creative.tracking.completions?.first {
            sdk.fireCompletion(tracking: creative.tracking, key: completion.key)
        }
        sdk.fireTracking(url: "https://api.admoai.com/v1/tracking?e=abc")

        // README "Third-party Event Trackers (automatic)" + response tree: the documented
        // field and entry type exist (renaming either breaks this build, as promised).
        let documentedTrackers: [ThirdPartyTracker]? = creative.tracking.thirdPartyTrackers
        if let entry = documentedTrackers?.first {
            let _: (String, String, String?, String?, String) =
                (entry.trackerId, entry.eventType, entry.matchType, entry.eventKey, entry.url)
        }

        #expect(void == ())
    }

    // MARK: - Journey Takeover Ads

    // Scenario: README "The sessionId contract" — sticky, per-request override, per-request clear
    @Test
    func testDocumentedSessionIdSurfaceExists() {
        var sdk = AdMoai(config: docConfig(), sessionId: "trip-9f3c-2025")
        #expect(sdk.sessionId == "trip-9f3c-2025")

        sdk.setSessionId("trip-a17d-2025")
        #expect(sdk.sessionId == "trip-a17d-2025")

        let overridden = sdk.createRequestBuilder()
            .addPlacement(key: "home")
            .setSessionId("just-this-request")
            .build()
        #expect(overridden.sessionId == "just-this-request")

        let cleared = sdk.createRequestBuilder()
            .addPlacement(key: "home")
            .clearSessionId()
            .build()
        #expect(cleared.sessionId == nil)

        // The sticky value survives both.
        #expect(sdk.sessionId == "trip-a17d-2025")
        sdk.clearSessionId()
        #expect(sdk.sessionId == nil)
    }

    // Scenario: README "journeyOpt — three states". The docs claim exactly `.optIn`/`.optOut`
    //   with wire values "in"/"out", and that omitting is a distinct third state.
    @Test
    func testDocumentedJourneyOptSurfaceExists() {
        #expect(JourneyOpt.optIn.rawValue == "in")
        #expect(JourneyOpt.optOut.rawValue == "out")

        let sdk = AdMoai(config: docConfig())
        let optedIn = sdk.createRequestBuilder()
            .addPlacement(key: "home").setJourneyOpt(.optIn).build()
        #expect(optedIn.journeyOpt == .optIn)

        let omitted = sdk.createRequestBuilder()
            .addPlacement(key: "home").setJourneyOpt(.optIn).clearJourneyOpt().build()
        #expect(omitted.journeyOpt == nil)
    }

    // Scenario: README "Reading Journey metadata" — all thirteen documented accessors
    @Test
    func testDocumentedJourneyAccessorsExist() throws {
        let creative = try docCreative(
            journey: """
            {
                "dealId": "deal_1", "instanceId": "inst_1", "definitionKey": "ride",
                "stageId": "s1", "stageKey": "pre_ride", "stageNodeId": "n1",
                "sessionId": "trip-1", "optStatus": "in", "isCompletion": false,
                "pricingModel": "cpt", "fallbackBillingMode": "bill_per_stage"
            }
            """
        )

        #expect(creative.isJourneyAd)
        #expect(creative.journeyDealId == "deal_1")
        #expect(creative.journeyInstanceId == "inst_1")
        #expect(creative.journeyDefinitionKey == "ride")
        #expect(creative.journeyStageId == "s1")
        #expect(creative.journeyStageKey == "pre_ride")
        #expect(creative.journeyStageNodeId == "n1")
        #expect(creative.journeySessionId == "trip-1")
        #expect(creative.journeyOptStatus == .optIn)
        #expect(creative.journeyPricingModel == "cpt")
        #expect(creative.journeyFallbackBillingMode == "bill_per_stage")
        #expect(creative.isJourneyCompletion == false)
        #expect(creative.hasCompletionUrl == false)
    }

    // Scenario: README "No-ad is correct behaviour" — `decision.isNoAd`
    @Test
    func testDocumentedNoAdSurfaceExists() throws {
        let decision = try JSONDecoder().decode(
            Decision.self, from: Data(#"{"placement":"home","creatives":[]}"#.utf8)
        )
        #expect(decision.isNoAd)
        #expect(!decision.hasCreative)
    }

    // MARK: - Video

    // Scenario: README "Detecting Video Ads" and the VAST double-count rule
    @Test
    func testDocumentedVideoSurfaceExists() throws {
        let creative = try docCreative(journey: nil)
        #expect(creative.isJsonDelivery() == false)
        #expect(creative.isVastTagDelivery() == false)
        #expect(creative.isVastXmlDelivery() == false)
        _ = creative.getVastTagUrl()
        _ = creative.getVastTagUrl(mediaType: "video/mp4", mediaDelivery: "progressive")
        _ = creative.getVastXmlBase64()
        _ = creative.getVastXmlBase64(mediaType: "video/mp4", mediaDelivery: "streaming")
    }

    // MARK: - Response Structure

    // Scenario: README "Response Structure" — every documented node of the tree, including the
    //   five tracking lists (so `completions` is discoverable) and `journey`.
    @Test
    func testDocumentedResponseTreeExists() throws {
        let creative = try docCreative(journey: nil)
        _ = creative.contents
        _ = creative.advertiser
        _ = creative.template?.key
        _ = creative.template?.style
        _ = creative.metadata?.adId
        _ = creative.delivery
        _ = creative.vast?.tagUrl
        _ = creative.vast?.xmlBase64
        _ = creative.journey
        _ = creative.verificationScriptResources

        _ = creative.tracking.impressions
        _ = creative.tracking.clicks
        _ = creative.tracking.custom
        _ = creative.tracking.videoEvents
        _ = creative.tracking.completions
        #expect(creative.tracking.getImpressionUrl(key: "default") != nil)
        #expect(creative.tracking.getClickUrl(key: "nope") == nil)
        #expect(creative.tracking.getCustomUrl(key: "nope") == nil)
        #expect(creative.tracking.getVideoEventUrl(key: "nope") == nil)
        #expect(creative.tracking.getCompletionUrl(key: "nope") == nil)
        #expect(creative.tracking.hasTrackingFor(type: .impression, key: "default"))
    }

    // MARK: - Audience signals

    // Scenario: README "Audience signals" — every call and type the guide shows
    @Test
    func testDocumentedAudienceSignalsSurfaceExists() throws {
        var sdk = AdMoai(config: docConfig())

        let builder = try sdk.createRequestBuilder()
            .addPlacement(key: "home")
            .setAgeGroup(.age25To34)
            .setGender(.preferNotToSay)
            .setAccountType(.personal)
            .setSubscriptionStatus(.noSubscription)
            .setAccountTenure(.days0To30)
            .setActivityFrequency30d(.zero)
            .setLastActivityRecency(.never)
            .setPublisherSegments(["airport_commuter", "high_value"])
        _ = try builder.setPublisherSegments(nil)
        _ = builder.disableDeviceCollection()
        #expect(throws: SDKError.self) { try builder.setPublisherSegments(["not valid"]) }
        #expect(AudienceSignals.Key.allCases.count == 8)

        sdk.setDeviceCarrier("Example Mobile")
        sdk.enableDeviceCategoryCollection()
        sdk.setDeviceCategory(.tablet)
        sdk.setDeviceCategory(nil)
        sdk.clearDeviceConfig()
        sdk.resetDeviceConfig()

        let refusal = APIError.validationError([])
        if case let .validationError(errors) = refusal {
            #expect(errors.map(\.code).isEmpty)
        }

        // README "Reading an error code"
        let rejected: APIError = .requestRejected(status: 400, errors: [])
        if case let .requestRejected(status, errors) = rejected {
            #expect(status == 400)
            #expect(errors.isEmpty)
        }
        for refusal in rejected.engineErrors {
            let code: Int = refusal.code
            let message: String = refusal.message
            _ = (code, message)
        }
        let status: Int? = rejected.httpStatus
        #expect(status == 400)
        // README "Upgrading from 1.9.0"
        switch APIError.requestRejected(status: 429, errors: []) {
        case .requestRejected(429, _), .clientError(.tooManyRequests): break
        case .requestRejected(410, _), .clientError(.gone): Issue.record("410 is not 429")
        default: Issue.record("a 429 matches the back-off case")
        }
    }

    // Scenario: README "Carousel" — slides in server order, read through `getContent(key:)`, and
    // the three slide trackers
    @Test
    func testDocumentedCarouselSurfaceExists() throws {
        let sdk = AdMoai(config: docConfig())
        let json = """
        {"contents": [{"key": "slides", "type": "slides", "value": [
            {"slideId": "slide_b", "position": 2,
             "contents": [{"key": "image", "value": "https://cdn.example/b.png", "type": "image"},
                          {"key": "destination_url", "value": "https://example.com/b", "type": "url"}]},
            {"slideId": "slide_a", "position": 1,
             "contents": [{"key": "headline", "value": "A", "type": "text"}]}
         ]}], "metadata": {"effectiveStandardFormatKey": "carousel"}, "advertiser": {}, "tracking": {}}
        """
        let creative = try JSONDecoder().decode(Creative.self, from: Data(json.utf8))

        #expect(creative.metadata?.effectiveStandardFormatKey == "carousel")
        #expect(creative.slides.map(\.slideId) == ["slide_b", "slide_a"]) // never re-sorted
        let first = try #require(creative.slides.first)
        let position: Int = first.position
        #expect(position == 2)
        #expect(first.contents.getContent(key: "image")?.value.description == "https://cdn.example/b.png")
        #expect(first.contents.getContent(key: "destination_url")?.value.description == "https://example.com/b")
        #expect(creative.slides[1].contents.getContent(key: "image") == nil)
        let tracking: SlideTracking? = first.tracking
        #expect(tracking == nil) // a slide without tracking still renders

        let view: () = sdk.trackSlideView(first)
        let views: () = sdk.trackSlideViews(creative.slides)
        let click: () = sdk.trackSlideClick(first, in: creative)
        _ = (view, views, click)
    }

    // Scenario: README "Branded Assets" — `metadata.assetContext`, the three content keys and
    // `fireAssetTap`; README "Reading the pins" — `pinImage` read the same way
    @Test
    func testDocumentedBrandedAssetsSurfaceExists() throws {
        let sdk = AdMoai(config: docConfig())
        let json = """
        {"contents": [
            {"key": "branded_image", "value": "https://cdn.example/car.png", "type": "image"},
            {"key": "accessible_label", "value": "Acme car", "type": "text"},
            {"key": "destination_url", "value": "https://example.com", "type": "url"},
            {"key": "pinImage", "value": "https://cdn.example/pin.png", "type": "image"}
         ], "metadata": {"effectiveStandardFormatKey": "branded_assets", "assetContext": "vehicle_marker"},
         "advertiser": {}, "tracking": {}}
        """
        let creative = try JSONDecoder().decode(Creative.self, from: Data(json.utf8))
        let contents = creative.contents

        #expect(creative.metadata?.assetContext == "vehicle_marker")
        #expect(contents.getContent(key: "branded_image")?.value.description == "https://cdn.example/car.png")
        #expect(contents.getContent(key: "accessible_label")?.value.description == "Acme car")
        #expect(contents.getContent(key: "destination_url")?.value.description == "https://example.com")
        #expect(contents.getContent(key: "pinImage")?.value.description == "https://cdn.example/pin.png")

        let tap: () = sdk.fireAssetTap(tracking: creative.tracking)
        let click: () = sdk.fireClick(tracking: creative.tracking)
        _ = (tap, click)
    }

    // MARK: - Lead Generation forms

    // Scenario: README "Lead Generation forms" / "Step 1": opt in, user change, opt out, dispose all
    @Test
    @MainActor
    func testLeadGenerationOptInSurfaceExists() {
        var sdk = AdMoai(config: docConfig())
        #expect(!sdk.interactiveExperiencesEnabled)

        let profile = ConsentAwareValues(
            profile: [.fullName: "Alex Rider", .email: "alex@example.com"],
            viewerConsented: true
        )
        #expect(profile.availableKeys == [.fullName, .email])
        sdk.enableInteractiveExperiences(valueProvider: profile)
        #if canImport(UIKit)
            #expect(sdk.interactiveExperiencesEnabled)
        #else
            #expect(!sdk.interactiveExperiencesEnabled) // macOS has no secure form view
        #endif

        // A new signed-in user: a new provider, or opt out on logout.
        sdk.enableInteractiveExperiences(valueProvider: NoPrefillProvider())
        #expect(NoPrefillProvider().availableKeys.isEmpty)
        sdk.setUserConfig(id: "user_456")
        sdk.disposeAllLeadForms()
        sdk.clearUserConfig()
        sdk.disableInteractiveExperiences()
        #expect(!sdk.interactiveExperiencesEnabled)
    }

    // Scenario: README "Lead Generation forms" / "Step 2": the switch over `interactiveExperience`
    // and the no-opt-in controller path
    @Test
    @MainActor
    func testLeadGenerationReadingSurfaceExists() throws {
        let sdk = AdMoai(config: docConfig())
        let plain = try docCreative(journey: nil)
        #expect(plain.interactiveExperience == nil)

        var served: [String] = []
        for creative in [plain] {
            switch creative.interactiveExperience {
            case nil:
                served.append("native")
            case .unsupported?:
                break
            case let .leadGeneration(experience)?:
                served.append("lead")
                // Not opted in: no controller, so the app does not show the creative.
                #expect(sdk.makeLeadFormController(for: experience, presentation: .inline) == nil)
                #expect(sdk.makeLeadFormController(for: experience, presentation: .fullScreen) == nil)
            }
        }
        #expect(served == ["native"])
    }

    #if canImport(UIKit) && canImport(SafariServices)
        // Scenario: README "Lead Generation forms" / "Quick start": the documented host compiles
        // and is built; its request and tap are never run, so no form is opened.
        @Test
        @MainActor
        func testLeadGenerationQuickStartSurfaceExists() {
            let ads = AppAds(userId: "user_123", viewerConsented: true)
            let host = LeadFormHost(ads: ads, presenter: UIViewController(), container: UIView())
            host.creativeDidAppear() // no creative yet: fires nothing
            host.creativeTapped() // no creative yet: returns at once
            host.screenDidAppear() // no form: offers nothing
            ads.userSignedIn(
                id: "user_456",
                values: ConsentAwareValues(profile: [.email: "a@b.c"], viewerConsented: true)
            )
            ads.userSignedOut()
            #expect(!backPressed(controller: nil))
            _ = host.loadAd(fullScreen:)
            #if canImport(SwiftUI)
                _ = InlineLeadForm.self
                _ = presentLeadForm
            #endif
        }
    #endif
}

// MARK: - Support

/// A well-formed creative with an optional `journey` block, used to type-check the documented
/// read surface without inventing a second fixture format.
private func docCreative(journey: String?) throws -> Creative {
    let journeyFragment = journey.map { ",\n    \"journey\": \($0)" } ?? ""
    let json = """
    {
        "contents": [{"key": "headline", "value": "Hi", "type": "text"}],
        "advertiser": {"id": "adv1", "name": "Acme"},
        "template": {"key": "standard", "style": "default"},
        "tracking": {"impressions": [{"key": "default", "url": "https://h/v1/tracking?e=a"}]},
        "metadata": {
            "adId": "a", "creativeId": "c", "templateId": "t", "placementId": "p",
            "priority": "standard"
        }\(journeyFragment)
    }
    """
    return try JSONDecoder().decode(Creative.self, from: Data(json.utf8))
}

// Scenario: README "Lead Generation forms" / "Step 1" and "Step 2": the opt-in calls, the user change,
// and the provider that answers from memory, as documented.
final class NoPrefillProvider: LeadFormValueProvider {
    var availableKeys: Set<StandardAttributeKey> {
        []
    }
}

// Scenario: README "Lead Generation forms" / "Step 5": a provider that honors the viewer's consent.
final class ConsentAwareValues: LeadFormValueProvider {
    private let profile: [StandardAttributeKey: String]
    private let viewerConsented: Bool

    init(profile: [StandardAttributeKey: String], viewerConsented: Bool) {
        self.profile = profile
        self.viewerConsented = viewerConsented
    }

    var availableKeys: Set<StandardAttributeKey> {
        viewerConsented ? Set(profile.keys) : []
    }

    func value(for key: StandardAttributeKey) async -> String? {
        viewerConsented ? profile[key] : nil
    }
}

#if canImport(UIKit) && canImport(SafariServices)
    // Scenario: README "Lead Generation forms" / "Quick start": the listing as in the README, without
    // its three import lines (this file already imports AdMoai, SafariServices and UIKit).
    // README-BEGIN: quick-start
    // swiftformat:disable all

    /// The viewer's profile, held in memory. The SDK reads `availableKeys` on every ad request.
    /// Without the viewer's consent it lists no key and gives no value.
    final class ProfileValues: LeadFormValueProvider {
        private let profile: [StandardAttributeKey: String] = [
            .fullName: "Alex Rider",
            .email: "alex@example.com",
        ]
        private let viewerConsented: Bool

        init(viewerConsented: Bool) {
            self.viewerConsented = viewerConsented
        }

        var availableKeys: Set<StandardAttributeKey> {
            viewerConsented ? Set(profile.keys) : []
        }

        /// Called off the main thread, after a tap: do not touch UIKit here.
        func value(for key: StandardAttributeKey) async -> String? {
            viewerConsented ? profile[key] : nil
        }
    }

    /// The app's one `AdMoai`, built once at app setup and handed to every screen that shows ads.
    /// It is a class so every screen reads the same value: `AdMoai` is a struct, and the user set by
    /// `setUserConfig` lives in the copy it was called on.
    @MainActor
    final class AppAds {
        private(set) var sdk: AdMoai
        /// Moves on every user change, so an ad requested for the previous user can be dropped.
        private(set) var userGeneration = 0

        init(userId: String, viewerConsented: Bool) {
            sdk = AdMoai(config: SDKConfig(baseUrl: "https://api.admoai.com", apiVersion: "2025-11-01"))
            sdk.setUserConfig(id: userId)
            sdk.enableInteractiveExperiences(valueProvider: ProfileValues(viewerConsented: viewerConsented))
        }

        func userSignedIn(id: String, values: LeadFormValueProvider) {
            sdk.setUserConfig(id: id)                    // a new id disposes every live form
            sdk.enableInteractiveExperiences(valueProvider: values)
            userGeneration += 1
        }

        func userSignedOut() {
            sdk.clearUserConfig()
            sdk.disableInteractiveExperiences()
            userGeneration += 1
        }
    }

    @MainActor
    final class LeadFormHost: LeadFormControllerDelegate {
        private let ads: AppAds                          // the app's one AdMoai, never a new one per slot
        private let container: UIView                    // you own its size, scrolling and keyboard insets
        private weak var presenter: UIViewController?
        private var creative: Creative?
        private var controller: LeadFormController?      // keep it while the creative is on screen
        private var inlineForm: UIView?
        private var closeButton: UIButton?
        private var presentedForm: UIViewController?
        private var retryAlert: UIAlertController?
        private var creativeUserGeneration = 0          // the user the shown creative was chosen for
        private var loadingOverlay: UIView?

        init(ads: AppAds, presenter: UIViewController, container: UIView) {
            self.ads = ads
            self.presenter = presenter
            self.container = container
        }

        // MARK: Request and render

        func loadAd(fullScreen: Bool) async throws {
            let generation = ads.userGeneration
            let request = ads.sdk.createRequestBuilder()
                .addPlacement(key: "home", format: .native)
                .build()
            let response = try await ads.sdk.requestAds(request)
            // The user changed while the ad loaded: it was chosen for someone else, so drop it.
            guard ads.userGeneration == generation else { return }
            guard let creative = response.body.data?.first?.creatives?.first else { return }
            controller?.dispose()                        // a new ad replaces the previous one and its form
            controller = nil
            if self.creative != nil {
                hideCreative()                           // a previous ordinary ad: no form disposal hides it
            }
            self.creative = nil

            switch creative.interactiveExperience {
            case nil:
                self.creative = creative
                creativeUserGeneration = generation
                render(creative)                         // an ordinary creative
            case .unsupported?:
                return                                   // do not show it: a tap would open nothing
            case let .leadGeneration(experience)?:
                let presentation: LeadFormPresentation = fullScreen ? .fullScreen : .inline
                guard let controller = ads.sdk.makeLeadFormController(for: experience, presentation: presentation) else {
                    return                               // not opted in, or no secure form view: do not show it
                }
                controller.delegate = self
                self.controller = controller
                self.creative = creative
                creativeUserGeneration = generation
                render(creative)
                controller.prepare()                     // optional: warms the form while the creative is on screen
            }
        }

        /// Call it when the creative is actually on screen, as for any creative.
        func creativeDidAppear() {
            guard let creative, ads.userGeneration == creativeUserGeneration else { return }
            ads.sdk.fireImpression(tracking: creative.tracking)
        }

        // MARK: The tap

        func creativeTapped() {
            guard let creative else { return }
            guard ads.userGeneration == creativeUserGeneration else {
                hideCreative()                           // chosen for the previous user: never opened for this one
                self.creative = nil
                return
            }
            guard let controller else {
                if openDestination(creative) {           // an ordinary creative: click only when it opened
                    ads.sdk.fireClick(tracking: creative.tracking)
                }
                return
            }
            guard inlineForm == nil, presentedForm == nil else {
                // The form is already up. After a retryable failure whose offer could not be shown
                // (the form was off screen), the tap retries.
                if case .failed(_, retryable: true) = controller.state, retryAlert == nil {
                    showLoading(true)
                    controller.retry()
                }
                return
            }
            if controller.presentation == .fullScreen,
               presenter?.viewIfLoaded?.window == nil || presenter?.presentedViewController != nil {
                return                                   // nothing to present from: no open, no click
            }
            controller.open()                            // first: it can end the form at once

            switch controller.state {
            case .expired, .disposed, .failed(_, retryable: false):
                closeForm(controller)                    // no click: there is no form to show
                return
            default:
                break
            }

            ads.sdk.fireClick(tracking: creative.tracking)   // once; the SDK fires no second click
            switch controller.presentation {
            case .inline:
                let form = controller.formView
                form.frame = container.bounds
                form.autoresizingMask = [.flexibleWidth, .flexibleHeight]   // follows rotation
                container.addSubview(form)
                inlineForm = form
                addCloseControl()                        // the form draws no Close while it loads
            case .fullScreen:
                let form = controller.formViewController   // cached: the same one every time
                presentedForm = form
                presenter?.present(form, animated: true) { [weak self] in
                    // The transition is still finishing inside this block: offer on the next main-loop turn.
                    DispatchQueue.main.async { self?.screenDidAppear() }
                }
            }
            if controller.state != .visible {
                showLoading(true)                        // laid OVER the form's view, never instead of it
            }
        }


        /// Call it when the form is back in view: from `viewDidAppear`, when an inline form's cell is
        /// displayed again, and after another form's retry offer closed. A retryable failure that arrived
        /// while the offer could not be shown gets it now. The listing calls it once a full-screen form has
        /// finished sliding in.
        func screenDidAppear() {
            guard let controller, inlineForm != nil || presentedForm != nil,
                  case .failed(_, retryable: true) = controller.state else { return }
            if offerRetry(for: controller) {
                showLoading(false)
            }
        }

        // MARK: LeadFormControllerDelegate

        func leadFormController(_ controller: LeadFormController, didChange state: LeadFormState) {
            if case .failed(_, retryable: true) = state {
                // the retry offer stays while the form is failed
            } else {
                withdrawRetryOffer()
            }
            switch state {
            case .visible:
                showLoading(false)
            case .failed(_, retryable: true):
                // The loading UI, with its Close, stays until the retry offer is really on screen: the
                // viewer always has a way out. Before a tap there is nothing to offer; the tap retries.
                if inlineForm != nil || presentedForm != nil, offerRetry(for: controller) {
                    showLoading(false)
                }
            case .failed(_, retryable: false), .expired:
                closeForm(controller)
            case .disposed:                              // closed by you or by the SDK
                removeForm(controller)
            default:
                break                                    // idle ... readyToShow, submitting, submitted
            }
        }

        func leadFormControllerDidRequestClose(_ controller: LeadFormController) {
            closeForm(controller)                        // the form's Close or "Not now"
        }

        func leadFormController(_ controller: LeadFormController, openExternalURL url: URL, purpose: LeadFormLinkPurpose) {
            // Never inside the form. A full-screen form is on screen: present the link from it.
            (presentedForm ?? presenter)?.present(SFSafariViewController(url: url), animated: true)
        }

        // MARK: The way out

        /// Presented OVER the form, so a full-screen modal does not hide it. Retry or Close, never a dead end.
        /// Shown only while the form's view is in a window, from a presenter that is in a window and is not
        /// presenting or transitioning. Otherwise nothing is shown now (and the loading UI with its Close
        /// stays): `screenDidAppear()` offers it when the form is back in view.
        @discardableResult
        private func offerRetry(for controller: LeadFormController) -> Bool {
            guard retryAlert == nil, controller.formView.window != nil,
                  let host = presentedForm ?? presenter, host.viewIfLoaded?.window != nil,
                  host.presentedViewController == nil, host.transitionCoordinator == nil else { return false }
            let alert = UIAlertController(title: "Could not load the form", message: nil, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Retry", style: .default) { [weak self] _ in
                self?.retryAlert = nil
                self?.showLoading(true)                  // back to the loading UI, with its Close
                controller.retry()
            })
            alert.addAction(UIAlertAction(title: "Close", style: .cancel) { [weak self] _ in
                self?.retryAlert = nil
                controller.dispose()
            })
            host.present(alert, animated: true)
            guard host.presentedViewController === alert else { return false }   // refused: never kept
            retryAlert = alert
            return true
        }

        private func withdrawRetryOffer() {
            retryAlert?.dismiss(animated: false)
            retryAlert = nil
        }

        /// An inline form draws no Close while it loads or between its first stage and its confirmation.
        private func addCloseControl() {
            let button = UIButton(type: .system, primaryAction: UIAction { [weak self] _ in
                self?.controller?.dispose()
            })
            button.setTitle("Close", for: .normal)
            button.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(button)                 // over the form, in the corner
            NSLayoutConstraint.activate([
                button.topAnchor.constraint(equalTo: container.topAnchor, constant: 8),
                button.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
            ])
            closeButton = button
        }

        private func closeForm(_ controller: LeadFormController) {
            controller.dispose()                         // reports .disposed, which removes the form
        }

        private func removeForm(_ controller: LeadFormController) {
            withdrawRetryOffer()
            closeButton?.removeFromSuperview()
            inlineForm?.removeFromSuperview()
            presentedForm?.presentingViewController?.dismiss(animated: true)   // the form, not an alert above it
            closeButton = nil
            inlineForm = nil
            presentedForm = nil
            showLoading(false)
            if self.controller === controller {
                self.controller = nil
                creative = nil                           // a tap must not fire a click for a form that is gone
                hideCreative()                           // or request a new ad
            }
        }

        // MARK: Your app's own UI (stubs)

        private func render(_ creative: Creative) {}
        private func hideCreative() {}

        /// Your loading UI, laid OVER the form's view, never instead of it: the form keeps loading under it.
        /// A full-screen form has no Close of its own while it loads, so the overlay carries one.
        private func showLoading(_ on: Bool) {
            guard on else {
                loadingOverlay?.removeFromSuperview()
                loadingOverlay = nil
                return
            }
            guard loadingOverlay == nil, let controller else { return }
            let overlay = UIView(frame: .zero)
            overlay.backgroundColor = .systemBackground
            let spinner = UIActivityIndicatorView(style: .large)
            spinner.translatesAutoresizingMaskIntoConstraints = false
            spinner.startAnimating()
            overlay.addSubview(spinner)
            NSLayoutConstraint.activate([
                spinner.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
                spinner.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
            ])
            if presentedForm != nil {
                let close = UIButton(type: .system, primaryAction: UIAction { [weak self] _ in
                    self?.controller?.dispose()
                })
                close.setTitle("Close", for: .normal)
                close.translatesAutoresizingMaskIntoConstraints = false
                overlay.addSubview(close)
                NSLayoutConstraint.activate([
                    close.topAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.topAnchor, constant: 8),
                    close.trailingAnchor.constraint(equalTo: overlay.trailingAnchor, constant: -8),
                ])
            }
            let parent: UIView = presentedForm?.view ?? controller.formView
            overlay.frame = parent.bounds
            overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            parent.addSubview(overlay)
            loadingOverlay = overlay
        }
        private func openDestination(_ creative: Creative) -> Bool { false }   // true when it opened
    }

    // swiftformat:enable all
    // README-END: quick-start

    #if canImport(SwiftUI)
        // Scenario: README "Lead Generation forms" / "Quick start" / "SwiftUI": the listing as in the README,
        // without its import lines.
        // README-BEGIN: swiftui
        // swiftformat:disable all

        /// An inline form inside a SwiftUI hierarchy. Keep the controller in an object that outlives the
        /// view (a model or view model): releasing the controller tears the form down.
        struct InlineLeadForm: UIViewRepresentable {
            let controller: LeadFormController

            func makeUIView(context: Context) -> UIView {
                controller.formView
            }

            func updateUIView(_ uiView: UIView, context: Context) {}
        }

        /// A full-screen form is presented by a view controller: use the one that hosts your SwiftUI view.
        @MainActor
        func presentLeadForm(_ controller: LeadFormController, from host: UIViewController) {
            host.present(controller.formViewController, animated: true)
        }
        // swiftformat:enable all
        // README-END: swiftui
    #endif

    // Scenario: README "Lead Generation forms" / "Step 7": your own back control.
    @MainActor
    func backPressed(controller: LeadFormController?) -> Bool {
        controller?.handleBack() == true
    }
#endif
