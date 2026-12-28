/// Tam (complete) belirlenimci sonlu otomat. Her durum ve sembol için geçiş tanımlıdır;
/// geçersiz olaylar tuzak duruma gider.
public struct DFA: Sendable {
    public let alphabet: [String]
    public let names: [String]
    /// Satır satır düzleştirilmiş geçiş tablosu: table[durum * |Σ| + sembol]
    public let table: [Int32]
    public let start: Int
    public let accepting: [Bool]
    /// Kabul durumuna ulaşılamayan durumlar. Buraya düşen iz hiçbir devamla düzelmez.
    public let isTrap: [Bool]

    public var stateCount: Int { names.count }
    public var tableBytes: Int { table.count * MemoryLayout<Int32>.size }

    public init(alphabet: [String], names: [String], table: [Int32], start: Int, accepting: [Bool]) {
        precondition(table.count == names.count * alphabet.count && accepting.count == names.count)
        self.alphabet = alphabet
        self.names = names
        self.table = table
        self.start = start
        self.accepting = accepting
        self.isTrap = DFA.deadStates(k: alphabet.count, table: table, accepting: accepting)
    }

    @inline(__always)
    public func step(_ state: Int, _ symbol: Int) -> Int {
        Int(table[state * alphabet.count + symbol])
    }

    public func run(_ word: [String]) -> Int? {
        var state = start
        for name in word {
            guard let symbol = alphabet.firstIndex(of: name) else { return nil }
            state = step(state, symbol)
        }
        return state
    }

    public func accepts(_ word: [String]) -> Bool { run(word).map { accepting[$0] } ?? false }

    /// Kabul durumlarından geriye doğru arama; ulaşılamayanlar tuzaktır.
    private static func deadStates(k: Int, table: [Int32], accepting: [Bool]) -> [Bool] {
        let n = accepting.count
        var reverse = [[Int32]](repeating: [], count: n)
        for s in 0..<n { for a in 0..<k { reverse[Int(table[s * k + a])].append(Int32(s)) } }
        var dead = accepting.map { !$0 }
        var stack = accepting.indices.filter { accepting[$0] }
        while let s = stack.popLast() {
            for p in reverse[s] where dead[Int(p)] {
                dead[Int(p)] = false
                stack.append(Int(p))
            }
        }
        return dead
    }

    /// Alfabeyi genişletir: kuralın ilgilenmediği semboller her durumda kendine döner
    /// (ters izdüşüm). Farklı alfabeli kuralların kesişimi böyle alınabilir.
    public func lifted(to larger: [String]) -> DFA {
        var t = [Int32]()
        for s in 0..<stateCount {
            for name in larger {
                if let a = alphabet.firstIndex(of: name) { t.append(Int32(step(s, a))) }
                else { t.append(Int32(s)) }
            }
        }
        return DFA(alphabet: larger, names: names, table: t, start: start, accepting: accepting)
    }
}

// MARK: - Çarpım otomatı

public struct ProductDFA: Sendable {
    public let dfa: DFA
    /// Her çarpım durumunun bileşen durumları.
    public let components: [[Int]]
    /// Erişilebilirliğe bakılmadan |Q1| · |Q2| · …
    public let theoreticalCount: Int
}

public func product(_ parts: [DFA]) -> ProductDFA {
    let alphabet = parts[0].alphabet
    precondition(parts.allSatisfy { $0.alphabet == alphabet }, "alfabeler aynı olmalı")
    let first = parts.map(\.start)
    var index = [first: 0]
    var states = [first]
    var table = [Int32]()
    var i = 0
    while i < states.count {
        let current = states[i]
        for a in alphabet.indices {
            let next = zip(parts, current).map { $0.step($1, a) }
            if let known = index[next] {
                table.append(Int32(known))
            } else {
                index[next] = states.count
                table.append(Int32(states.count))
                states.append(next)
            }
        }
        i += 1
    }
    let names = states.map { s in "(" + zip(parts, s).map { $0.names[$1] }.joined(separator: ", ") + ")" }
    let accepting = states.map { s in zip(parts, s).allSatisfy { $0.accepting[$1] } }
    return ProductDFA(
        dfa: DFA(alphabet: alphabet, names: names, table: table, start: 0, accepting: accepting),
        components: states,
        theoreticalCount: parts.map(\.stateCount).reduce(1, *))
}

// MARK: - Minimizasyon ve eşdeğerlik

extension DFA {
    /// Bölüntü inceltme (Moore). Başlangıçta kabul / ret olarak ayrılan sınıflar,
    /// geçişleri farklı sınıflara giden durumlar kalmayana kadar bölünür.
    /// Dönen `classOf`, eski durumdan yeni duruma eşlemedir (erişilemeyen durum: -1).
    public func minimized() -> (dfa: DFA, classOf: [Int]) {
        let k = alphabet.count
        var seen = [Bool](repeating: false, count: stateCount)
        var order = [start]
        seen[start] = true
        var i = 0
        while i < order.count {
            for a in 0..<k {
                let t = step(order[i], a)
                if !seen[t] { seen[t] = true; order.append(t) }
            }
            i += 1
        }

        var cls = [Int](repeating: -1, count: stateCount)
        for s in order { cls[s] = accepting[s] ? 1 : 0 }
        var count = Set(order.map { cls[$0] }).count
        while true {
            var ids = [[Int]: Int]()
            var next = cls
            for s in order {
                var signature = [cls[s]]
                signature.reserveCapacity(k + 1)
                for a in 0..<k { signature.append(cls[step(s, a)]) }
                if let id = ids[signature] { next[s] = id }
                else { next[s] = ids.count; ids[signature] = ids.count }
            }
            cls = next
            if ids.count == count { break }
            count = ids.count
        }

        var members = [[Int]](repeating: [], count: count)
        for s in order { members[cls[s]].append(s) }
        var t = [Int32]()
        for m in members { for a in 0..<k { t.append(Int32(cls[step(m[0], a)])) } }
        let result = DFA(
            alphabet: alphabet,
            names: members.map { m in m.count == 1 ? names[m[0]] : "{" + m.map { names[$0] }.joined(separator: " ") + "}" },
            table: t, start: cls[start], accepting: members.map { accepting[$0[0]] })
        return (result, cls)
    }

    /// İki otomatın dilleri farklıysa onları ayıran en kısa kelimeyi, aynıysa nil döndürür.
    public func counterexample(to other: DFA) -> [String]? {
        precondition(alphabet == other.alphabet)
        struct Pair: Hashable { let a: Int, b: Int }
        var queue: [(Pair, [String])] = [(Pair(a: start, b: other.start), [])]
        var seen: Set<Pair> = [queue[0].0]
        var i = 0
        while i < queue.count {
            let (p, word) = queue[i]
            if accepting[p.a] != other.accepting[p.b] { return word }
            for a in alphabet.indices {
                let next = Pair(a: step(p.a, a), b: other.step(p.b, a))
                if seen.insert(next).inserted { queue.append((next, word + [alphabet[a]])) }
            }
            i += 1
        }
        return nil
    }

    public func isEquivalent(to other: DFA) -> Bool { counterexample(to: other) == nil }
}
