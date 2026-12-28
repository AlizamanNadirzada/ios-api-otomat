import Foundation

/// Ağ katmanındaki farklı iş parçacıklarından gelen olayları sıraya koyar ve izleyiciye verir.
public final class MonitorHub: @unchecked Sendable {
    public struct Entry: Identifiable, Sendable {
        public let id: Int
        public let event: APIEvent
        public let violation: Violation?
        public let states: [String]
    }
    public struct Snapshot: Sendable {
        public let entries: [Entry]
        public let verdict: Verdict
        public let sessionStates: [String]
        public let requests: [(id: String, states: [String])]
        public var violations: [Violation] { entries.compactMap(\.violation) }
    }

    public static let shared = MonitorHub(rules: try! RuleSet.bundled())

    public let rules: RuleSet
    private let lock = NSLock()
    private var monitor: TraceMonitor
    private var entries: [Entry] = []
    private var lastSeen: [String: Date] = [:]
    private var listener: (@Sendable () -> Void)?

    public init(rules: RuleSet) {
        self.rules = rules
        monitor = TraceMonitor(rules)
    }

    /// Olay geçerliyse true. Geçersiz olay günlüğe yazılır ama durumu değiştirmez.
    @discardableResult
    public func record(_ symbol: String, _ requestID: String? = nil) -> Bool {
        lock.lock()
        let event = APIEvent(symbol, requestID)
        let violation = monitor.record(event)
        entries.append(Entry(id: entries.count, event: event, violation: violation,
                             states: monitor.ruleStates(of: requestID)))
        if let requestID { lastSeen[requestID] = monitor.instances[requestID] == nil ? nil : Date() }
        let notify = listener
        lock.unlock()
        notify?()
        return violation == nil
    }

    /// Verilen süreden uzun zamandır sonuç bekleyen istekler. Eksik yanıt sonlu bir
    /// ön ekte otomatla çürütülemediği için zaman aşımıyla bulunur.
    public func staleRequests(olderThan seconds: TimeInterval) -> [String] {
        lock.withLock {
            lastSeen.filter { id, date in
                guard let s = monitor.instances[id] else { return false }
                return !monitor.dfa.accepting[s] && Date().timeIntervalSince(date) > seconds
            }.keys.sorted()
        }
    }

    public func reset() {
        lock.lock()
        monitor = TraceMonitor(rules)
        entries = []
        lastSeen = [:]
        let notify = listener
        lock.unlock()
        notify?()
    }

    public func onChange(_ action: (@Sendable () -> Void)?) { lock.withLock { listener = action } }

    public func snapshot() -> Snapshot {
        lock.withLock {
            Snapshot(entries: entries, verdict: monitor.verdict,
                     sessionStates: monitor.ruleStates(of: nil),
                     requests: monitor.instances.keys.sorted().map { ($0, monitor.ruleStates(of: $0)) })
        }
    }
}
