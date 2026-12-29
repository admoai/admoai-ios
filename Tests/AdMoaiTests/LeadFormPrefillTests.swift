@testable import AdMoai
import Foundation
import Testing

/// The scenarios of `Sources/AdMoai/LeadFormPrefill.feature`, one test per scenario.
struct LeadFormPrefillTests {
    private final class Provider: LeadFormValueProvider, @unchecked Sendable {
        private let lock = NSLock()
        private var asked: [StandardAttributeKey] = []
        let values: [StandardAttributeKey: String]
        let delaysMs: [StandardAttributeKey: Int]

        init(_ values: [StandardAttributeKey: String], delaysMs: [StandardAttributeKey: Int] = [:]) {
            self.values = values
            self.delaysMs = delaysMs
        }

        var availableKeys: Set<StandardAttributeKey> {
            Set(values.keys)
        }

        var askedKeys: [StandardAttributeKey] {
            lock.lock()
            defer { lock.unlock() }
            return asked
        }

        func value(for key: StandardAttributeKey) async -> String? {
            lock.lock()
            asked.append(key)
            lock.unlock()
            if let delay = delaysMs[key] {
                // Deliberately ignores cancellation: a provider that does not cooperate.
                var remaining = delay
                while remaining > 0 {
                    try? await Task.sleep(nanoseconds: 10_000_000)
                    remaining -= 10
                }
            }
            return values[key]
        }
    }

    // Scenario 1
    @Test func theAppsValuesReachTheFormOnceWithinTheDeadline() async {
        let provider = Provider([.email: "a@b.co", .phone: "+34123"])
        let result = await LeadFormPrefill.lookup(keys: [.email, .phone], provider: provider, timeoutMs: 1000)
        #expect(result == [.email: "a@b.co", .phone: "+34123"])
        #expect(Set(provider.askedKeys) == [.email, .phone])
        #expect(provider.askedKeys.count == 2)
        #expect(LeadFormBridge.Limits.prefillLookupTimeoutMs == 1500)
    }

    // Scenario 2
    @Test func onlyValuesTheFormMayReceiveAreSent() {
        #expect(LeadFormPrefill.sanitize("   ", for: .firstName) == nil)
        #expect(LeadFormPrefill.sanitize("", for: .firstName) == nil)
        #expect(LeadFormPrefill.sanitize(nil, for: .firstName) == nil)
        #expect(LeadFormPrefill.sanitize(String(repeating: "x", count: 257), for: .lastName) == nil)
        let exact = String(repeating: "x", count: LeadFormBridge.Limits.maxPrefillValueLength)
        #expect(LeadFormPrefill.sanitize(exact, for: .lastName) == exact)
        #expect(LeadFormPrefill.sanitize("  Ana \n", for: .firstName) == "Ana")
        #expect(LeadFormPrefill.sanitize("unicorn", for: .gender) == nil)
        #expect(LeadFormPrefill.sanitize("female", for: .gender) == "female")
        #expect(LeadFormPrefill.sanitize("not-an-email", for: .email) == "not-an-email", "formats are the page's")
    }

    // Scenario 3
    @Test func aLateValueIsDiscarded() async {
        // Time is the test's: a manual clock and a manual timer, so a slow host cannot make the fast
        // value miss the deadline.
        let clock = FakeUptime()
        let timer = ManualSleep()
        let provider = GatedProvider()
        let lookup = Task {
            await LeadFormPrefill.lookup(
                keys: [.email, .phone], provider: provider, timeoutMs: 500,
                uptime: { clock.read() }, sleep: { await timer.sleep($0) }
            )
        }
        await waitUntilEmailIsRecorded(clock: clock, timer: timer, provider: provider)
        // The deadline passes and its timer ends the wait; then phone answers, late.
        clock.advance(ms: 501)
        timer.fire()
        let result = await boundedResult(of: lookup)
        provider.release()
        #expect(result == [.email: "a@b.co"])
    }

    // Scenario 4
    @Test func waitingStopsAsSoonAsEveryKeyAnswered() async {
        let provider = Provider([.email: "a@b.co", .phone: "+34123"])
        let start = Date()
        let result = await LeadFormPrefill.lookup(keys: [.email, .phone], provider: provider, timeoutMs: 10000)
        #expect(result.count == 2)
        #expect(Date().timeIntervalSince(start) < 3)
    }

    // Scenario 5
    @Test func anAppThatNeverAnswersCannotHoldTheForm() async {
        let clock = FakeUptime()
        let timer = ManualSleep()
        let provider = GatedProvider()
        let lookup = Task {
            await LeadFormPrefill.lookup(
                keys: [.email, .phone], provider: provider, timeoutMs: 500,
                uptime: { clock.read() }, sleep: { await timer.sleep($0) }
            )
        }
        await waitUntilEmailIsRecorded(clock: clock, timer: timer, provider: provider)
        // The deadline passes and phone has still not answered: the form gets what arrived.
        clock.advance(ms: 501)
        timer.fire()
        let result = await boundedResult(of: lookup)
        #expect(result == [.email: "a@b.co"])
        #expect(provider.isWaitingForPhone, "the lookup returned while phone was still unanswered")
        provider.release()
    }

    // Scenario 5, on the real timer: nothing has to beat the deadline, so a slow host cannot fail it,
    // and it fails if the default timer ever stops ending a lookup.
    @Test func theRealDeadlineEndsALookupNoKeyAnswers() async {
        let provider = Provider([.email: "a@b.co", .phone: "+34123"], delaysMs: [.email: 5000, .phone: 5000])
        let start = Date()
        let result = await LeadFormPrefill.lookup(keys: [.email, .phone], provider: provider, timeoutMs: 100)
        #expect(result.isEmpty)
        #expect(Date().timeIntervalSince(start) < 4)
    }

    // Scenario 6
    @Test func nothingIsAskedWhenThereIsNothingToAsk() async {
        let provider = Provider([.phone: "+34123"])
        let result = await LeadFormPrefill.lookup(keys: [], provider: provider, timeoutMs: 50)
        #expect(result.isEmpty)
        #expect(provider.askedKeys.isEmpty)
    }

    private final class FakeUptime: @unchecked Sendable {
        private let lock = NSLock()
        private var value: UInt64 = 1_000_000_000
        private var readCount = 0

        func read() -> UInt64 {
            lock.lock()
            defer { lock.unlock() }
            readCount += 1
            return value
        }

        /// How many times the lookup read the clock.
        var reads: Int {
            lock.lock()
            defer { lock.unlock() }
            return readCount
        }

        func advance(ms: UInt64) {
            lock.lock()
            value += ms * 1_000_000
            lock.unlock()
        }
    }

    /// The deadline's timer, ended by the test with `fire()` instead of by real time.
    private final class ManualSleep: @unchecked Sendable {
        private let lock = NSLock()
        private var waiting: CheckedContinuation<Void, Never>?
        private var fired = false

        var isWaiting: Bool {
            lock.lock()
            defer { lock.unlock() }
            return waiting != nil
        }

        func sleep(_: UInt64) async {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                lock.lock()
                if fired {
                    lock.unlock()
                    continuation.resume()
                } else {
                    waiting = continuation
                    lock.unlock()
                }
            }
        }

        func fire() {
            lock.lock()
            fired = true
            let continuation = waiting
            waiting = nil
            lock.unlock()
            continuation?.resume()
        }
    }

    /// The clock reads `lookup` makes before phone answers: one when it fixes the deadline, one when
    /// the timer computes how long to sleep, one when email's answer is recorded. No signal from
    /// outside the lookup says that email's answer was recorded, so the test counts the reads.
    private static let readsOnceEmailIsRecorded = 3

    /// Returns once the lookup has recorded email and is waiting on its timer and on phone, however
    /// slow the host. If `lookup` changes how often it reads the clock, the tests fail with a clear
    /// message after a generous real bound and never hang: one read fewer and this wait gives up; one
    /// read more and email is dropped, so the expected result does not match.
    private func waitUntilEmailIsRecorded(clock: FakeUptime, timer: ManualSleep, provider: GatedProvider) async {
        let start = Date()
        while !(clock.reads >= Self.readsOnceEmailIsRecorded && timer.isWaiting && provider.isWaitingForPhone) {
            if Date().timeIntervalSince(start) > 30 {
                Issue.record("email was never recorded (clock reads: \(clock.reads)): did lookup's clock reads change?")
                return
            }
            await Task.yield()
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
    }

    /// The lookup's result, or a recorded failure after a generous real bound instead of a hung suite
    /// (when the wait never ends: the timer never ended it, or the late answer did not).
    private func boundedResult(
        of lookup: Task<[StandardAttributeKey: String], Never>
    ) async -> [StandardAttributeKey: String]? {
        let once = ResumeOnce()
        let result = await withCheckedContinuation { (continuation: CheckedContinuation<
            [StandardAttributeKey: String]?,
            Never
        >) in
            once.set(continuation)
            Task { await once.resume(with: lookup.value) }
            Task {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                once.resume(with: nil)
            }
        }
        if result == nil {
            Issue.record("the lookup never returned")
        }
        return result
    }

    private final class ResumeOnce: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<[StandardAttributeKey: String]?, Never>?

        func set(_ continuation: CheckedContinuation<[StandardAttributeKey: String]?, Never>) {
            lock.lock()
            self.continuation = continuation
            lock.unlock()
        }

        func resume(with value: [StandardAttributeKey: String]?) {
            lock.lock()
            let continuation = self.continuation
            self.continuation = nil
            lock.unlock()
            continuation?.resume(returning: value)
        }
    }

    /// Answers email at once and phone only after `release()`.
    private final class GatedProvider: LeadFormValueProvider, @unchecked Sendable {
        private let lock = NSLock()
        private var released = false
        private var phoneAsked = false

        var availableKeys: Set<StandardAttributeKey> {
            [.email, .phone]
        }

        var isWaitingForPhone: Bool {
            lock.lock()
            defer { lock.unlock() }
            return phoneAsked && !released
        }

        func release() {
            lock.lock()
            released = true
            lock.unlock()
        }

        private func markPhoneAsked() {
            lock.lock()
            phoneAsked = true
            lock.unlock()
        }

        private var isReleased: Bool {
            lock.lock()
            defer { lock.unlock() }
            return released
        }

        func value(for key: StandardAttributeKey) async -> String? {
            guard key == .phone else { return "a@b.co" }
            markPhoneAsked()
            while !isReleased {
                try? await Task.sleep(nanoseconds: 5_000_000)
            }
            return "+34123"
        }
    }

    // Scenario 7
    @Test func aValueAfterTheDeadlineIsDroppedEvenBeforeTheWaitEnded() async {
        let clock = FakeUptime()
        let timer = ManualSleep()
        let provider = GatedProvider()
        let lookup = Task {
            await LeadFormPrefill.lookup(
                keys: [.email, .phone], provider: provider, timeoutMs: 5000,
                uptime: { clock.read() }, sleep: { await timer.sleep($0) }
            )
        }
        await waitUntilEmailIsRecorded(clock: clock, timer: timer, provider: provider)
        // The deadline passes but its timer never fires: only the late answer itself can end the wait.
        clock.advance(ms: 6000)
        provider.release()
        let result = await boundedResult(of: lookup)
        #expect(result == [.email: "a@b.co"])
        #expect(timer.isWaiting, "the wait ended by the late answer, not by the timer")
        timer.fire()
    }
}
