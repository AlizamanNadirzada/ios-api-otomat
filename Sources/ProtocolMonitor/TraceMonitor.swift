import AutomataKit
import Foundation

public struct APIEvent: Codable, Hashable, Sendable {
    public var symbol: String
    /// Oturum olaylarında nil.
    public var requestID: String?
    public init(_ symbol: String, _ requestID: String? = nil) {
        self.symbol = symbol
        self.requestID = requestID
    }
}

public enum Verdict: String, Sendable {
    case complete    // iz kabul durumunda: bütün akışlar kapandı
    case violation   // hiçbir devam izi düzeltemez
    case open        // geçerli bir izin ön eki; karar için erken
}

public struct Violation: Sendable, Identifiable {
    public let id = UUID()
    public let index: Int
    public let event: APIEvent
    public let ruleIDs: [String]
    public let stateBefore: String
}

/// Parametrik izleyici. Her açık istek için otomatın ayrı bir örneği yürütülür.
/// Bir isteğin örneği, kendi olaylarını ve bütün oturum olaylarını görür.
///
/// `base`, yalnızca oturum olaylarını görmüş örnektir. Yeni istek onun kopyasıyla başlar;
/// durumu yeniden `base` ile aynı olan istek unutulabilir, çünkü bundan sonraki
/// davranışları ayırt edilemez. Bellek böylece toplam değil, açık istek sayısıyla büyür.
public struct TraceMonitor: Sendable {
    public enum Mode: Sendable {
        /// İhlalden sonra durum değişmez; hatalı olay atlanır ve izleme sürer (uygulama içi kullanım).
        case skipInvalid
        /// İlk ihlalde hüküm kesinleşir (biçimsel tanım, deneylerde kullanılır).
        case latch
    }

    public let dfa: DFA
    public let mode: Mode
    private let ruleSet: RuleSet?
    private let symbols: [String: Int]
    private let sessionSymbols: [Bool]
    public private(set) var base: Int
    public private(set) var instances: [String: Int] = [:]
    public private(set) var eventCount = 0
    public private(set) var firstViolation: Violation?

    /// `minimal` seçilirse durumlar birleştiği için ihlalin hangi kurala ait olduğu söylenemez.
    public init(_ rules: RuleSet, minimal: Bool = false, mode: Mode = .skipInvalid) {
        dfa = minimal ? rules.minimal : rules.product.dfa
        ruleSet = minimal ? nil : rules
        self.mode = mode
        symbols = Dictionary(uniqueKeysWithValues: rules.alphabet.enumerated().map { ($1, $0) })
        sessionSymbols = rules.alphabet.map(rules.sessionEvents.contains)
        base = dfa.start
    }

    @discardableResult
    public mutating func record(_ event: APIEvent) -> Violation? {
        guard let a = symbols[event.symbol] else { return nil }
        defer { eventCount += 1 }
        if mode == .latch, firstViolation != nil { return nil }

        if sessionSymbols[a] {
            let next = dfa.step(base, a)
            if dfa.isTrap[next] { return report(event, a, from: base) }
            // Önce bütün örnekler denetlenir; ihlal varsa hiçbirinin durumu değişmez.
            for (_, s) in instances where dfa.isTrap[dfa.step(s, a)] { return report(event, a, from: s) }
            base = next
            for (id, s) in instances {
                let n = dfa.step(s, a)
                instances[id] = n == next ? nil : n
            }
            return nil
        }

        let id = event.requestID ?? ""
        let current = instances[id] ?? base
        let next = dfa.step(current, a)
        if dfa.isTrap[next] { return report(event, a, from: current) }
        instances[id] = next == base ? nil : next
        return nil
    }

    private mutating func report(_ event: APIEvent, _ a: Int, from state: Int) -> Violation {
        var broken = [String]()
        if let ruleSet {
            for (rule, s) in zip(ruleSet.rules, ruleSet.product.components[state])
            where rule.dfa.isTrap[rule.dfa.step(s, a)] { broken.append(rule.id) }
        }
        let v = Violation(index: eventCount, event: event, ruleIDs: broken, stateBefore: dfa.names[state])
        if firstViolation == nil { firstViolation = v }
        return v
    }

    public var verdict: Verdict {
        if mode == .latch, firstViolation != nil { return .violation }
        return dfa.accepting[base] && instances.values.allSatisfy { dfa.accepting[$0] } ? .complete : .open
    }

    /// Bir isteğin (nil: oturumun) kural başına durum adları.
    public func ruleStates(of requestID: String?) -> [String] {
        guard let ruleSet else { return [] }
        let state = requestID.flatMap { instances[$0] } ?? base
        return zip(ruleSet.rules, ruleSet.product.components[state]).map { $0.dfa.names[$1] }
    }
}
