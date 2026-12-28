import AutomataKit
import ProtocolMonitor
import SwiftUI

struct AutomataView: View {
    @State private var maxRetry = 2
    private var rules: RuleSet { (try? RuleSet.bundled(maxRetry: maxRetry)) ?? MonitorHub.shared.rules }

    var body: some View {
        let rules = rules
        NavigationStack {
            List {
                Section {
                    Stepper("Retry sınırı k = \(maxRetry)", value: $maxRetry, in: 0...5)
                }
                Section("Çarpım ve minimizasyon") {
                    LabeledContent("Kuramsal |Q₁|·|Q₂|·|Q₃|", value: "\(rules.product.theoreticalCount)")
                    LabeledContent("Erişilebilir çarpım", value: "\(rules.product.dfa.stateCount)")
                    LabeledContent("Minimal DFA", value: "\(rules.minimal.stateCount)")
                    LabeledContent("Diller eşdeğer mi?", value: rules.product.dfa.isEquivalent(to: rules.minimal) ? "evet" : "hayır")
                }
                Section("Kurallar") {
                    ForEach(rules.rules, id: \.id) { rule in
                        NavigationLink {
                            TransitionTable(title: "\(rule.id) \(rule.title)", dfa: rule.dfa)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(rule.id) \(rule.title)").font(.headline)
                                Text(rule.message).font(.caption).foregroundStyle(.secondary)
                                Text("DFA: \(rule.dfa.stateCount) durum").font(.caption.monospaced())
                            }
                        }
                    }
                }
            }
            .navigationTitle("Otomatlar")
        }
    }
}

/// Her durum için geçişler; tuzağa giden semboller tek satırda toplanır.
private struct TransitionTable: View {
    let title: String
    let dfa: DFA

    var body: some View {
        List(dfa.names.indices, id: \.self) { s in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(dfa.names[s]).font(.headline)
                    if s == dfa.start { Text("başlangıç").font(.caption).foregroundStyle(.blue) }
                    if dfa.accepting[s] { Text("kabul").font(.caption).foregroundStyle(.green) }
                    if dfa.isTrap[s] { Text("tuzak").font(.caption).foregroundStyle(.red) }
                }
                ForEach(targets(of: s), id: \.to) { row in
                    Text("\(row.symbols.joined(separator: ", ")) → \(dfa.names[row.to])")
                        .font(.caption.monospaced())
                        .foregroundStyle(dfa.isTrap[row.to] ? .red : .primary)
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func targets(of s: Int) -> [(to: Int, symbols: [String])] {
        Dictionary(grouping: dfa.alphabet.indices) { dfa.step(s, $0) }
            .map { (to: $0.key, symbols: $0.value.map { dfa.alphabet[$0] }) }
            .sorted { $0.to < $1.to }
    }
}
