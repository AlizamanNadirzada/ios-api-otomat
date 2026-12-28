/// λ geçişli belirlenimsiz sonlu otomat.
public struct NFA: Sendable {
    public let alphabet: [String]
    public private(set) var lambda: [[Int]] = []
    public private(set) var moves: [[(symbol: Int, to: Int)]] = []
    public internal(set) var start = 0
    public internal(set) var accept = 0

    public var stateCount: Int { lambda.count }

    init(alphabet: [String]) { self.alphabet = alphabet }

    mutating func newState() -> Int {
        lambda.append([]); moves.append([])
        return lambda.count - 1
    }
    mutating func addLambda(_ from: Int, _ to: Int) { lambda[from].append(to) }
    mutating func addMove(_ from: Int, _ symbol: Int, _ to: Int) { moves[from].append((symbol, to)) }

    public func closure(_ states: Set<Int>) -> Set<Int> {
        var result = states
        var stack = Array(states)
        while let s = stack.popLast() {
            for t in lambda[s] where result.insert(t).inserted { stack.append(t) }
        }
        return result
    }

    /// Alt küme kuruluşu. `subsets[i]`, i numaralı DFA durumunun temsil ettiği NFA durumlarıdır.
    public func determinized() -> (dfa: DFA, subsets: [[Int]]) {
        let first = closure([start])
        var index = [first: 0]
        var sets = [first]
        var table = [Int32]()
        var i = 0
        while i < sets.count {
            for a in alphabet.indices {
                var target = Set<Int>()
                for s in sets[i] { for m in moves[s] where m.symbol == a { target.insert(m.to) } }
                let next = closure(target)
                if let known = index[next] { table.append(Int32(known)) }
                else {
                    index[next] = sets.count
                    table.append(Int32(sets.count))
                    sets.append(next)
                }
            }
            i += 1
        }
        let names = sets.indices.map { sets[$0].isEmpty ? "∅" : "q\($0)" }
        let dfa = DFA(alphabet: alphabet, names: names, table: table, start: 0,
                      accepting: sets.map { $0.contains(accept) })
        return (dfa, sets.map { $0.sorted() })
    }
}
