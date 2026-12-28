import AutomataKit
import ProtocolMonitor

func theory() throws {
    let rules = try RuleSet.bundled()
    print("## Kurallar")
    for r in rules.rules {
        print("\(r.id) NFA=\(r.nfaStateCount.map(String.init) ?? "-") DFA=\(r.dfa.stateCount) minimal=\(r.dfa.minimized().dfa.stateCount)")
        if r.id == "K3" { print("   minimal sınıflar:", r.dfa.minimized().dfa.names.joined(separator: " ")) }
    }

    print("\n## K2: NFA-λ -> DFA")
    let file = try RuleFile.bundled()
    let node = try RegexNode.parse(file.rules[1].regex!)
    let own = file.alphabet.filter { ["request", "response", "error", "cancel", "unauthorized", "retry"].contains($0) }
    let nfa = try NFA(node, alphabet: own)
    let (dfa, subsets) = nfa.determinized()
    print("NFA=\(nfa.stateCount) DFA=\(dfa.stateCount) minimal=\(dfa.minimized().dfa.stateCount)")
    print("durum | alt küme boyu |", own.joined(separator: " | "))
    for s in 0..<dfa.stateCount {
        let row = own.indices.map { dfa.names[dfa.step(s, $0)] }
        print((dfa.accepting[s] ? "*" : " ") + dfa.names[s], "|", subsets[s].count, "|", row.joined(separator: " | "))
    }
    print("minimal sınıflar:", dfa.minimized().dfa.names)

    print("\n## Çarpım")
    print("k | K3 | kuramsal | erişilebilir | minimal | tablo tam B | tablo minimal B")
    for k in 0...5 {
        let r = try RuleSet.bundled(maxRetry: k)
        precondition(r.product.dfa.isEquivalent(to: r.minimal))
        print(k, r.rules[2].dfa.stateCount, r.product.theoreticalCount, r.product.dfa.stateCount,
              r.minimal.stateCount, r.product.dfa.tableBytes, r.minimal.tableBytes, separator: " | ")
    }

    print("\n## n istek tek otomatta (k = 2)")
    print("n | |Σ| | erişilebilir | minimal | tablo KB")
    for n in 1...3 {
        let big = interleaved(rules, requests: n)
        let small = big.minimized().dfa
        print(n, big.alphabet.count, big.stateCount, small.stateCount,
              String(format: "%.1f", Double(small.tableBytes) / 1024), separator: " | ")
    }
}

/// n farklı istek kimliğini tek bir DFA'da izleyen otomat. Oturum olayları bütün
/// bileşenleri, istek olayları yalnızca kendi bileşenini ilerletir.
func interleaved(_ rules: RuleSet, requests n: Int) -> DFA {
    let d = rules.minimal
    var symbols: [(name: String, own: Int, target: Int?)] = []
    for (a, name) in rules.alphabet.enumerated() {
        if rules.sessionEvents.contains(name) { symbols.append((name, a, nil)) }
        else { for i in 0..<n { symbols.append(("\(name)_\(i + 1)", a, i)) } }
    }
    let trap: [Int32] = [-1]
    let first = [Int32](repeating: Int32(d.start), count: n)
    var index = [first: 0]
    var states = [first]
    var table = [Int32]()
    var i = 0
    while i < states.count {
        let current = states[i]
        for s in symbols {
            var next = current
            if current != trap {
                if let t = s.target { next[t] = Int32(d.step(Int(current[t]), s.own)) }
                else { for j in 0..<n { next[j] = Int32(d.step(Int(current[j]), s.own)) } }
                if next.contains(where: { d.isTrap[Int($0)] }) { next = trap }
            }
            if let known = index[next] { table.append(Int32(known)) }
            else { index[next] = states.count; table.append(Int32(states.count)); states.append(next) }
        }
        i += 1
    }
    return DFA(alphabet: symbols.map(\.name), names: states.indices.map { "\($0)" }, table: table, start: 0,
               accepting: states.map { s in s != trap && s.allSatisfy { d.accepting[Int($0)] } })
}
