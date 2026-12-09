import Foundation
#if canImport(OSLog)
    import OSLog
#endif

/// Fires the tracking URL the form's activation listed for each form event, at most once per
/// event per controller.
///
/// The page only ever names an event; the URL is the one `activated` carried, so a later message
/// can never make the SDK request an address of the page's choosing. The URL is never logged.
@MainActor
final class LeadFormTracking {
    /// Sends one URL and reports whether it reached the server (see ``BeaconSession/fire(_:completion:)``).
    typealias Send = @Sendable (URL, @escaping @Sendable (Bool) -> Void) -> Void

    /// The retry schedule after a failed first attempt: three attempts in all, 1 s then 2 s apart.
    nonisolated static let defaultRetryDelaysMs = [1000, 2000]

    private let send: Send
    /// The pair of the ad answer that carried the form (BR-5): every event carries it.
    private let timing: DecisionTiming?
    /// How long the form took to load (BR-5b), once the page answered `prepared`.
    private var formLoadMs: Int64?
    private let retryDelaysMs: [Int]
    private let logger: Logger
    private var urls: [LeadFormEvent: URL] = [:]
    private var hasActivated = false
    private var fired = Set<LeadFormEvent>()

    init(
        send: @escaping Send,
        timing: DecisionTiming? = nil,
        retryDelaysMs: [Int] = LeadFormTracking.defaultRetryDelaysMs,
        logger: Logger
    ) {
        self.send = send
        self.timing = timing
        self.retryDelaysMs = retryDelaysMs
        self.logger = logger
    }

    /// Remembers the URLs of the first activation: nothing is fired yet. A later activation (the
    /// page was reloaded and activated again) never replaces them.
    func activated(events: [LeadFormEvent: URL]) {
        guard !hasActivated else { return }
        hasActivated = true
        urls = events
    }

    /// The page is being loaded (again): a load time measured before belongs to the old load.
    func formLoadStarted() {
        formLoadMs = nil
    }

    /// The page answered `prepared` `ms` milliseconds after its latest load started.
    func formLoaded(ms: Int64) {
        formLoadMs = max(ms, 0)
    }

    /// The form reported `name`. Fires its URL the first time, never again. The timing values are
    /// added once, here, so every retry sends the same address.
    func event(_ name: LeadFormEvent) {
        guard let given = urls[name], fired.insert(name).inserted else { return }
        fire(url: given, label: name.rawValue)
    }

    /// Sends `given` with the timing values every form event carries, off the main actor and with
    /// the same retry schedule. `label` names the event in the failure log; the URL is never logged.
    func fire(url given: URL, label: String) {
        let url = timing.flatMap { URL(string: $0.appended(to: given.absoluteString, formLoadMs: formLoadMs)) } ?? given
        let send = send
        let delays = retryDelaysMs
        let logger = logger
        // Off the main actor and never awaited: a slow or failing beacon cannot hold the form.
        Task.detached {
            for attempt in 0 ... delays.count {
                let delivered = await withCheckedContinuation { continuation in
                    send(url) { continuation.resume(returning: $0) }
                }
                if delivered {
                    return
                }
                guard attempt < delays.count else { break }
                try? await Task.sleep(nanoseconds: UInt64(delays[attempt]) * 1_000_000)
            }
            logger.warning("Lead form event \(label, privacy: .public) could not be reported")
        }
    }
}
