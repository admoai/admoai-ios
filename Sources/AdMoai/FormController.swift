import Foundation

// MARK: - The general form entry point

@MainActor
public extension AdMoai {
    /// Creates the controller for the form a creative opens when tapped, of any type: a survey or a
    /// Lead Generation form. The general entry point beside ``makeLeadFormController(for:presentation:)``,
    /// which keeps working unchanged for lead forms.
    ///
    /// Returns `nil` when the creative carries no usable form (``Creative/formExperience`` is `nil`),
    /// when the app did not declare the form's type (``enablePreferenceCollector()`` for surveys,
    /// ``enableInteractiveExperiences(valueProvider:)`` for lead forms), or when the platform has no
    /// secure form view. A survey needs no value provider. Do not show a creative whose form has no
    /// controller: there would be nothing for a tap to open.
    func makeFormController(
        for creative: Creative,
        presentation: LeadFormPresentation
    ) -> LeadFormController? {
        guard let form = creative.formExperience,
              interactiveExperienceBox.isEnabled(for: form.type) else { return nil }
        guard LeadFormBridge.isContractInstanceId(form.formInstanceId) else {
            config.logger.warning("Form not created: the descriptor's formInstanceId is malformed")
            return nil
        }
        #if canImport(WebKit)
            return LeadFormController(
                form: form,
                presentation: presentation,
                transport: SecureFormWebView(launchURL: form.launchUrl, logger: config.logger),
                logger: config.logger,
                optIn: interactiveExperienceBox,
                fireTracking: { url, done in dispatchTracking(url: url.absoluteString, completion: done) }
            )
        #else
            return nil
        #endif
    }
}

// MARK: - Receipt

public extension LeadFormState {
    /// The receipt id of the completed response, for any form type: the lead id of a Lead
    /// Generation form, the response id of a survey. `nil` until the form is submitted. An opaque
    /// receipt: never an answer.
    var responseId: String? {
        if case let .submitted(id, _) = self {
            return id
        }
        return nil
    }
}
