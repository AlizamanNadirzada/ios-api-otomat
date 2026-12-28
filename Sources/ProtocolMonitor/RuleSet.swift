import AutomataKit
import Foundation

public enum RuleError: Error { case invalid(String) }

/// `kurallar.json` dosyasının şeması. Bir kural ya düzgün ifadeyle ya da geçiş listesiyle yazılır.
public struct RuleFile: Codable, Sendable {
    public struct Rule: Codable, Sendable {
        public var id: String
        public var title: String
        public var message: String
        public var regex: String?
        /// Düzgün ifadeden üretilen durumlara okunur ad verir: ad -> o duruma götüren kelime.
        public var stateNames: [String: String]?
        public var automaton: Automaton?
    }
    public struct Automaton: Codable, Sendable {
        /// Sınırlı sayaç. Derleyici sayacı durumlara açar: (durum, 0…maxCount).
        public var maxCount: Int
        public var start: String
        public var accepting: [String]
        public var transitions: [Transition]
    }
    public struct Transition: Codable, Sendable {
        public enum Count: String, Codable, Sendable { case increment, reset }
        public var from: String
        public var on: [String]
        public var to: String
        public var count: Count?
    }
    public var alphabet: [String]
    /// İstek kimliği taşımayan, bütün istekleri ilgilendiren olaylar.
    public var sessionEvents: [String]
    public var rules: [Rule]

    public static func bundled() throws -> RuleFile {
        guard let url = Bundle.module.url(forResource: "kurallar", withExtension: "json") else {
            throw RuleError.invalid("kurallar.json bulunamadı")
        }
        return try JSONDecoder().decode(RuleFile.self, from: Data(contentsOf: url))
    }
}

/// JSON kurallarının derlenmiş hâli: kural başına DFA, çarpım otomatı ve minimal otomat.
public struct RuleSet: Sendable {
    public struct Rule: Sendable {
        public let id: String
        public let title: String
        public let message: String
        public let dfa: DFA
        /// Düzgün ifadeyle yazılmış kurallarda ara adım olan NFA'nın durum sayısı.
        public let nfaStateCount: Int?
    }
    public let alphabet: [String]
    public let sessionEvents: Set<String>
    public let rules: [Rule]
    public let product: ProductDFA
    public let minimal: DFA

    public init(_ file: RuleFile) throws {
        guard Set(file.sessionEvents).isSubset(of: file.alphabet), !file.rules.isEmpty else {
            throw RuleError.invalid("oturum olayları alfabede olmalı ve en az bir kural bulunmalı")
        }
        alphabet = file.alphabet
        sessionEvents = Set(file.sessionEvents)
        rules = try file.rules.map { try RuleSet.compile($0, alphabet: file.alphabet) }
        product = AutomataKit.product(rules.map(\.dfa))
        minimal = product.dfa.minimized().dfa
    }

    public static func bundled(maxRetry: Int? = nil) throws -> RuleSet {
        var file = try RuleFile.bundled()
        if let maxRetry {
            for i in file.rules.indices { file.rules[i].automaton?.maxCount = maxRetry }
        }
        return try RuleSet(file)
    }

    private static func compile(_ rule: RuleFile.Rule, alphabet: [String]) throws -> Rule {
        if let text = rule.regex {
            let node = try RegexNode.parse(text)
            // Kural yalnızca ifadede geçen sembollerle ilgilenir; diğerleri durum değiştirmez.
            let own = alphabet.filter(node.symbols.contains)
            let nfa = try NFA(node, alphabet: own)
            let minimal = nfa.determinized().dfa.minimized().dfa
            var names = minimal.names
            for (name, word) in rule.stateNames ?? [:] {
                guard let s = minimal.run(word.split(separator: " ").map(String.init)) else {
                    throw RuleError.invalid("\(rule.id): \(name) için geçersiz kelime")
                }
                names[s] = name
            }
            let dfa = DFA(alphabet: own, names: names, table: minimal.table, start: minimal.start,
                          accepting: minimal.accepting).lifted(to: alphabet)
            return Rule(id: rule.id, title: rule.title, message: rule.message, dfa: dfa,
                        nfaStateCount: nfa.stateCount)
        }
        guard let automaton = rule.automaton else {
            throw RuleError.invalid("\(rule.id): regex veya automaton gerekli")
        }
        return Rule(id: rule.id, title: rule.title,
                    message: rule.message.replacingOccurrences(of: "{maxCount}", with: "\(automaton.maxCount)"),
                    dfa: try unfold(automaton, id: rule.id, alphabet: alphabet), nfaStateCount: nil)
    }

    /// Sayaçlı otomatı sıradan DFA'ya açar. Tanımsız geçişler ve sınırı aşan artışlar tuzağa gider.
    private static func unfold(_ a: RuleFile.Automaton, id: String, alphabet: [String]) throws -> DFA {
        struct State: Hashable { var name: String; var count: Int }
        var rules = [String: [String: RuleFile.Transition]]()
        for t in a.transitions {
            for symbol in t.on {
                guard alphabet.contains(symbol) else { throw RuleError.invalid("\(id): bilinmeyen sembol \(symbol)") }
                guard rules[t.from, default: [:]].updateValue(t, forKey: symbol) == nil else {
                    throw RuleError.invalid("\(id): \(t.from) durumunda \(symbol) için iki geçiş var")
                }
            }
        }
        var states: [State?] = [State(name: a.start, count: 0)]
        var index = [states[0]: 0]
        var table = [Int32]()
        var i = 0
        while i < states.count {
            for symbol in alphabet {
                var next: State?
                if let s = states[i], let t = rules[s.name]?[symbol] {
                    let count = switch t.count {
                    case .increment: s.count + 1
                    case .reset: 0
                    case nil: s.count
                    }
                    if count <= a.maxCount { next = State(name: t.to, count: count) }
                }
                if index[next] == nil { index[next] = states.count; states.append(next) }
                table.append(Int32(index[next]!))
            }
            i += 1
        }
        return DFA(alphabet: alphabet,
                   names: states.map { s in s.map { $0.count == 0 ? $0.name : "\($0.name)·\($0.count)" } ?? "∅" },
                   table: table, start: 0,
                   accepting: states.map { s in s.map { a.accepting.contains($0.name) } ?? false })
    }
}

extension RegexNode {
    var symbols: Set<String> {
        switch self {
        case .empty: []
        case .symbol(let s): [s]
        case .concat(let l, let r), .union(let l, let r): l.symbols.union(r.symbols)
        case .star(let n): n.symbols
        }
    }
}
