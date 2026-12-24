import Foundation

public extension AdMoai {
    /// Declares that this app shows Save to Wallet ads.
    ///
    /// Upgrading the SDK alone never declares it: until this is called, the app is never sent one.
    /// The ad is an ordinary creative. On a tap, open its `destination_url` exactly as received, in
    /// the system browser, and fire the creative's click. It needs no wallet code, no permission and
    /// no value provider. Independent of ``enableInteractiveExperiences(valueProvider:)`` and
    /// ``enablePreferenceCollector()``: an app is sent only the types it declared. Shared by every
    /// copy of this `AdMoai` value.
    ///
    /// These ads are served only on API version `2025-11-01`.
    func enableSaveToWallet() {
        interactiveExperienceBox.isSaveToWalletEnabled = true
    }

    /// Withdraws the Save to Wallet declaration: requests stop listing it.
    func disableSaveToWallet() {
        interactiveExperienceBox.isSaveToWalletEnabled = false
    }

    /// Whether this app declared Save to Wallet ads.
    var saveToWalletEnabled: Bool {
        interactiveExperienceBox.isSaveToWalletEnabled
    }
}
