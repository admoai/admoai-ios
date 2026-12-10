import AdMoai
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

// The previous release's listing still compiles
//
// Feature: An upgrade compiles the code a publisher already has
//   As a publisher who copied the README's Quick start of release 1.12.0 into my app
//   I want that listing to keep compiling, untouched, against every later SDK
//   So that upgrading the package never breaks my build
//
// What it is: the README "Lead Generation forms" / "Quick start" listing of release 1.12.0 (both
// blocks, the main one and the SwiftUI one), frozen. The body below is the code between
// `README-BEGIN` and `README-END` in `DocumentedAPITests.swift` at tag `v1.12.0`, verbatim; only
// the wrapper type is new, so it compiles beside the current copy.
//
// Why: an upgrade must compile publishers' existing code untouched (pre-mortem PM-10, ruling R3).
//
// Never edit it to make it compile: a compile failure here is a breaking change. Fix the SDK, not
// this file.
//
// Scenario: The 1.12.0 Quick start listing compiles against the current SDK with zero edits.
// Scenario: The wrapper type exists, so the suite reports this file.
#if canImport(UIKit) && canImport(SafariServices)
    enum PreviousRelease1_12_0Listing {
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
    }
#endif

struct PreviousReleaseListingTests {
    @Test func theFrozenListingIsCompiledByThisTarget() {
        #if canImport(UIKit) && canImport(SafariServices)
            #expect(String(describing: PreviousRelease1_12_0Listing.self) == "PreviousRelease1_12_0Listing")
        #endif
    }
}
