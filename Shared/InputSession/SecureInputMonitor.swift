@preconcurrency import Foundation

protocol SecureInputPresenting: AnyObject {
    func show(appName: String)
    func hide()
}

struct SecureInputEvaluation: Equatable, Sendable {
    let observation: SecureInputObservation
    let transition: SecureInputTransition?

    var isActive: Bool {
        observation.isEnabled
    }
}

final class SecureInputMonitor: @unchecked Sendable {
    private enum PresentationAction: Sendable {
        case show(String)
        case hide
    }

    private struct PresentationDecision: Sendable {
        let generation: UInt64
        let desired: SecureInputObservation?
    }

    private let detector: SecureInputDetecting
    private let capabilities: HostCapabilities
    private let presenter: SecureInputPresenting
    private let ownsPresentation: () -> Bool
    private let presentationEnabled: () -> Bool
    private let deliverOnMain: (@escaping @Sendable () -> Void) -> Void
    private let onTransition: (SecureInputTransition) -> Void
    private let stateQueue = DispatchQueue(label: "com.codetay.XKey.secure-input.state")
    private let deliveryQueue = DispatchQueue(label: "com.codetay.XKey.secure-input.delivery")
    private let stateQueueKey = DispatchSpecificKey<UInt8>()
    private let deliveryQueueKey = DispatchSpecificKey<UInt8>()

    private var stateMachine: SecureInputStateMachine
    private var currentObservation: SecureInputObservation
    private var desiredPresentation: SecureInputObservation?
    private var deliveredPresentation: SecureInputObservation?
    private var observationGeneration: UInt64 = 0
    private var presentationGeneration: UInt64 = 0
    private var validityGeneration: UInt64 = 0
    private var isValid = true
    /// Sticky until a current delivery consumes it, so an evaluation without remind that
    /// supersedes the reminding one cannot swallow the reminder.
    private var pendingRemind = false
    private var settleWorkItem: DispatchWorkItem?

    /// How often the keystroke watch samples. Short enough that a Secure Input interval
    /// long enough to swallow a typed key is seen while it is still on.
    private static let keystrokeWatchInterval: TimeInterval = 0.1
    /// How long the watch outlives the last key; after that the host's slow poll is enough.
    var keystrokeWatchIdleLimit: TimeInterval = 10
    /// Main thread only, like the tap callback that feeds them.
    private(set) var keystrokeWatchTimer: Timer?
    private var lastKeystrokeAt: TimeInterval = 0

    init(
        detector: SecureInputDetecting,
        stateMachine: SecureInputStateMachine = SecureInputStateMachine(),
        capabilities: HostCapabilities,
        presenter: SecureInputPresenting,
        ownsPresentation: @escaping () -> Bool,
        presentationEnabled: @escaping () -> Bool = { true },
        deliverOnMain: ((@escaping @Sendable () -> Void) -> Void)? = nil,
        onTransition: @escaping (SecureInputTransition) -> Void
    ) {
        self.detector = detector
        self.stateMachine = stateMachine
        self.capabilities = capabilities
        self.presenter = presenter
        self.ownsPresentation = ownsPresentation
        self.presentationEnabled = presentationEnabled
        self.deliverOnMain = deliverOnMain ?? SecureInputMonitor.mainDelivery
        self.onTransition = onTransition
        currentObservation = .inactive
        stateQueue.setSpecific(key: stateQueueKey, value: 1)
        deliveryQueue.setSpecific(key: deliveryQueueKey, value: 1)
    }

    /// Samples and reduces one observation atomically. Presentation and callbacks are
    /// sequenced separately and never execute while the state executor is held.
    /// - Parameter remind: re-show the warning even if it was already shown for this
    ///   holder. The toast auto-hides, so without this a long-lived holder (1Password
    ///   waiting for unlock) is announced once and then silently blocks typing.
    @discardableResult
    func evaluate(remind: Bool = false) -> SecureInputEvaluation {
        withState {
            guard isValid else {
                return SecureInputEvaluation(observation: currentObservation, transition: nil)
            }

            let observation = detector.observation
            let transition = stateMachine.evaluate(observation)
            // Hot path (every IMKit keystroke, every poll tick): off, still off, nothing
            // shown or pending to hide, so a delivery would only hop to main and do nothing.
            // Generations stay untouched so an in-flight delivery is not made stale.
            if !observation.isEnabled && transition == nil
                && desiredPresentation == nil && deliveredPresentation == nil {
                pendingRemind = false
                return SecureInputEvaluation(observation: observation, transition: nil)
            }
            pendingRemind = pendingRemind || remind
            currentObservation = observation
            observationGeneration &+= 1
            enqueueEvaluationDelivery(
                observation: observation,
                observationGeneration: observationGeneration,
                transition: transition,
                validityGeneration: validityGeneration
            )

            return SecureInputEvaluation(observation: observation, transition: transition)
        }
    }

    /// Reminder for an app switch or focus move, sampled once the move has settled.
    ///
    /// didActivateApplication (and IMKit activation) lands before the previous app's
    /// AppKit drops Secure Input: measured with an NSSecureTextField holder, the flag was
    /// still on at every notification and off 50ms later. Sampling there re-shows the
    /// warning for the field or app the user just left, and misses the one just entered.
    /// A newer call replaces a pending one, so a burst of moves shows one toast.
    /// ponytail: fixed delay, move to a settle-until-stable check if 250ms ever proves short.
    func remindAfterSettle() {
        let work = DispatchWorkItem { [weak self] in
            self?.evaluate(remind: true)
        }
        withState {
            settleWorkItem?.cancel()
            settleWorkItem = work
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    /// Call on the main thread for every key the event tap hands to the engine.
    ///
    /// Secure Input blinds the tap, so keys typed while it is on reach the screen but not
    /// the engine. The host drops the engine's buffer on the transition, which only works
    /// if the transition is seen: the 2s poll misses a short interval that brings no focus
    /// event, and the next tone key then rewrites text the engine never saw. Sampling fast
    /// only around typing closes that gap without waking an idle machine.
    func noteKeystroke() {
        lastKeystrokeAt = ProcessInfo.processInfo.systemUptime
        guard keystrokeWatchTimer == nil else { return }
        // A key reached the tap, so an "active" state left over from the slow poll is stale.
        // Clearing it now lets a re-activation by the same holder count as a transition.
        evaluate()
        let timer = Timer(timeInterval: Self.keystrokeWatchInterval, repeats: true) { [weak self] timer in
            guard let self, self.withState({ self.isValid }),
                  ProcessInfo.processInfo.systemUptime - self.lastKeystrokeAt < self.keystrokeWatchIdleLimit
            else {
                timer.invalidate()
                self?.keystrokeWatchTimer = nil
                return
            }
            self.evaluate()
        }
        RunLoop.main.add(timer, forMode: .common)
        keystrokeWatchTimer = timer
    }

    func invalidate() {
        withState {
            guard isValid else { return }
            isValid = false
            validityGeneration &+= 1
            observationGeneration &+= 1
            settleWorkItem?.cancel()
            settleWorkItem = nil
            desiredPresentation = nil
            presentationGeneration &+= 1
            enqueueInvalidationHide(generation: presentationGeneration)
        }
    }

    /// Test seam: waits until every delivery decision already emitted by the state
    /// executor has reached the injected main dispatcher.
    func waitForPendingDeliveries() {
        guard DispatchQueue.getSpecific(key: deliveryQueueKey) == nil else { return }
        deliveryQueue.sync {}
    }

    private func enqueueEvaluationDelivery(
        observation: SecureInputObservation,
        observationGeneration: UInt64,
        transition: SecureInputTransition?,
        validityGeneration: UInt64
    ) {
        deliveryQueue.async { [weak self] in
            guard let self else { return }
            self.deliverOnMain { [weak self] in
                guard let self else { return }

                let isCurrent = self.withState {
                    self.isValid
                        && self.observationGeneration == observationGeneration
                        && self.currentObservation == observation
                }
                if isCurrent {
                    // These closures read AppKit/main-owned host state. Sampling happens
                    // only inside the main dispatcher; the resulting Bool is the sole
                    // eligibility value that enters the state executor.
                    let eligible = self.capabilities.supports(.secureInputFeedback)
                        && self.ownsPresentation()
                        && self.presentationEnabled()
                    if let decision = self.presentationDecision(
                        observation: observation,
                        observationGeneration: observationGeneration,
                        eligible: eligible
                    ), let action = self.validatedPresentationAction(decision) {
                        self.perform(action)
                    }
                }

                if let transition {
                    let mayDeliverTransition = self.withState {
                        self.isValid && self.validityGeneration == validityGeneration
                    }
                    if mayDeliverTransition {
                        self.onTransition(transition)
                    }
                }
            }
        }
    }

    private func enqueueInvalidationHide(generation: UInt64) {
        deliveryQueue.async { [weak self] in
            guard let self else { return }
            self.deliverOnMain { [weak self] in
                guard let self else { return }
                let shouldHide = self.withState {
                    guard !self.isValid,
                          self.presentationGeneration == generation,
                          self.deliveredPresentation != nil
                    else { return false }
                    self.deliveredPresentation = nil
                    return true
                }
                if shouldHide {
                    self.presenter.hide()
                }
            }
        }
    }

    private func presentationDecision(
        observation: SecureInputObservation,
        observationGeneration: UInt64,
        eligible: Bool
    ) -> PresentationDecision? {
        withState {
            guard isValid,
                  self.observationGeneration == observationGeneration,
                  currentObservation == observation
            else { return nil }

            let desired = observation.isEnabled && eligible ? observation : nil
            if desired != desiredPresentation {
                desiredPresentation = desired
                presentationGeneration &+= 1
            }
            return PresentationDecision(generation: presentationGeneration, desired: desired)
        }
    }

    private func validatedPresentationAction(
        _ decision: PresentationDecision
    ) -> PresentationAction? {
        withState {
            guard isValid,
                  presentationGeneration == decision.generation,
                  desiredPresentation == decision.desired
            else { return nil }

            let remind = pendingRemind
            pendingRemind = false
            guard let desired = decision.desired else {
                guard deliveredPresentation != nil else { return nil }
                deliveredPresentation = nil
                return .hide
            }

            guard remind || deliveredPresentation != desired else { return nil }
            deliveredPresentation = desired
            return .show(desired.holderAppName)
        }
    }

    private func perform(_ action: PresentationAction) {
        switch action {
        case .show(let appName):
            presenter.show(appName: appName)
        case .hide:
            presenter.hide()
        }
    }

    private func withState<T>(_ operation: () -> T) -> T {
        if DispatchQueue.getSpecific(key: stateQueueKey) != nil {
            return operation()
        }
        return stateQueue.sync(execute: operation)
    }

    private nonisolated static func mainDelivery(_ action: @escaping @Sendable () -> Void) {
        if Thread.isMainThread {
            action()
        } else {
            RunLoop.main.perform(inModes: [.common], block: action)
        }
    }

    static let disabled = SecureInputMonitor(
        detector: DisabledSecureInputDetector(),
        capabilities: HostCapabilities(supported: []),
        presenter: DisabledSecureInputPresenter(),
        ownsPresentation: { false },
        onTransition: { _ in }
    )
}

/// One process-level runtime can expose several detection entry points while retaining
/// one monitor state, so physical-tap and marked-text callbacks share edge deduplication.
final class SecureInputHostRuntime {
    let monitor: SecureInputMonitor

    init(monitor: SecureInputMonitor) {
        self.monitor = monitor
    }

    @discardableResult
    func evaluatePhysicalInput() -> Bool {
        monitor.evaluate().isActive
    }

    @discardableResult
    func evaluateMarkedTextInput() -> Bool {
        monitor.evaluate().isActive
    }
}

private struct DisabledSecureInputDetector: SecureInputDetecting {
    let observation: SecureInputObservation = .inactive
}

private final class DisabledSecureInputPresenter: SecureInputPresenting {
    func show(appName: String) {}
    func hide() {}
}
