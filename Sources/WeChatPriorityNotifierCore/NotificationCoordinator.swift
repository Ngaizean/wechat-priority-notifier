import Foundation

/// Outcome of processing a single event through the coordinator, for
/// logging and CLI `monitor` output. Never carries body text.
public struct CoordinatorOutcome: Equatable, Sendable {
    public let sourceRecordId: String
    public let action: RuleAction
    public let reason: RuleReason
    public let deduped: Bool
    public let emitted: Bool

    public init(sourceRecordId: String, action: RuleAction, reason: RuleReason, deduped: Bool, emitted: Bool) {
        self.sourceRecordId = sourceRecordId
        self.action = action
        self.reason = reason
        self.deduped = deduped
        self.emitted = emitted
    }
}

public struct CoordinatorSummary: Equatable, Sendable {
    public let evaluated: Int
    public let notified: Int
    public let suppressed: Int
    public let deduped: Int

    public init(evaluated: Int, notified: Int, suppressed: Int, deduped: Int) {
        self.evaluated = evaluated
        self.notified = notified
        self.suppressed = suppressed
        self.deduped = deduped
    }
}

/// Ties together the rule engine, dedupe store, and notification emitter.
///
/// Pipeline per event:
///   extract event -> dedupe check -> rule decision -> emit (if notify & new)
public struct NotificationCoordinator {
    public let dedupeStore: DedupeStore
    public let emitter: NotificationEmitting

    public init(dedupeStore: DedupeStore, emitter: NotificationEmitting) {
        self.dedupeStore = dedupeStore
        self.emitter = emitter
    }

    /// Process a batch of already-extracted events. Returns per-event outcomes
    /// and an aggregate summary.
    public func process(
        events: [WeChatNotificationEvent],
        config: RuleConfig
    ) throws -> (outcomes: [CoordinatorOutcome], summary: CoordinatorSummary) {
        var outcomes: [CoordinatorOutcome] = []
        var notified = 0
        var suppressed = 0
        var deduped = 0

        for event in events {
            let decision = RuleEngine.decide(event: event, config: config)

            guard decision.action == .notify else {
                outcomes.append(CoordinatorOutcome(
                    sourceRecordId: event.sourceRecordId,
                    action: .suppress,
                    reason: decision.reason,
                    deduped: false,
                    emitted: false
                ))
                suppressed += 1
                continue
            }

            // Notify decision: check dedupe before emitting.
            let key = DedupeStore.dedupeKey(for: event)
            let isNew = try dedupeStore.seen(key)
            if isNew == false {
                outcomes.append(CoordinatorOutcome(
                    sourceRecordId: event.sourceRecordId,
                    action: .notify,
                    reason: decision.reason,
                    deduped: true,
                    emitted: false
                ))
                deduped += 1
                continue
            }

            let payload = NotificationFormatter.format(event: event, decision: decision, config: config)
            try emitter.emit(payload)

            outcomes.append(CoordinatorOutcome(
                sourceRecordId: event.sourceRecordId,
                action: .notify,
                reason: decision.reason,
                deduped: false,
                emitted: true
            ))
            notified += 1
        }

        let summary = CoordinatorSummary(
            evaluated: events.count,
            notified: notified,
            suppressed: suppressed,
            deduped: deduped
        )
        return (outcomes, summary)
    }
}
