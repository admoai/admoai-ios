import Foundation

/// A survey's step URLs, and which steps were already reported (`FormLifecycle.feature`).
///
/// The page sends one `step_event` per question step after `activated`, each carrying the sealed
/// URL of that step; later it reports `form_stage_reach` with the step's id. The SDK only looks the
/// URL up by id: it never builds or alters one, so the step's identity stays inside the signed
/// token. A step the page never announced is dropped, and a step is reported at most once per form
/// instance, however often the page reaches it or reloads.
@MainActor
final class FormStepEvents {
    private var urls: [String: URL] = [:]
    private var fired = Set<String>()

    /// Remembers `url` for `stepId`. A step already in the current table keeps its first URL.
    func stepEvent(stepId: String, url: URL) {
        guard urls[stepId] == nil else { return }
        urls[stepId] = url
    }

    /// The page was activated again: its step URLs are replaced by the ones it sends next. What was
    /// already fired stays fired.
    func activatedAgain() {
        urls = [:]
    }

    /// The URL to fire now for `stepId`: only one the page announced and that was never fired.
    func reached(stepId: String) -> URL? {
        guard let url = urls[stepId], fired.insert(stepId).inserted else { return nil }
        return url
    }
}
