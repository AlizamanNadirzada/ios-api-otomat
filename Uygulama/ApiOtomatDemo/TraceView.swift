import ProtocolMonitor
import SwiftUI

/// Kullanıcının olayları elle ekleyip otomatın adımlarını gördüğü ekran.
struct TraceView: View {
    @State private var monitor = TraceMonitor(MonitorHub.shared.rules, mode: .latch)
    @State private var events: [APIEvent] = []
    @State private var requestID = "a"

    private let rules = MonitorHub.shared.rules

    var body: some View {
        NavigationStack {
            Form {
                Section("Olay ekle") {
                    Picker("İstek", selection: $requestID) {
                        ForEach(["a", "b", "c"], id: \.self) { Text($0) }
                    }
                    .pickerStyle(.segmented)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104))], spacing: 8) {
                        ForEach(rules.alphabet, id: \.self) { symbol in
                            Button(symbol) { add(symbol) }
                                .font(.footnote.monospaced())
                                .buttonStyle(.bordered)
                                .tint(rules.sessionEvents.contains(symbol) ? .purple : .blue)
                        }
                    }
                }
                Section("Hüküm") {
                    switch monitor.verdict {
                    case .complete: Label("Geçerli iz", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    case .open: Label("Henüz belli değil", systemImage: "ellipsis.circle").foregroundStyle(.secondary)
                    case .violation:
                        Label("İhlal: \(monitor.firstViolation?.ruleIDs.joined(separator: ", ") ?? "")",
                              systemImage: "xmark.octagon.fill").foregroundStyle(.red)
                    }
                }
                Section("İz") {
                    Text(events.isEmpty ? "λ (boş kelime)" : events.map { e in
                        e.symbol + (e.requestID.map { "(\($0))" } ?? "")
                    }.joined(separator: " "))
                    .font(.callout.monospaced())
                    Button("Temizle", role: .destructive) {
                        events = []
                        monitor = TraceMonitor(rules, mode: .latch)
                    }
                    .disabled(events.isEmpty)
                }
            }
            .navigationTitle("İz Dene")
        }
    }

    private func add(_ symbol: String) {
        let event = APIEvent(symbol, rules.sessionEvents.contains(symbol) ? nil : requestID)
        events.append(event)
        monitor.record(event)
    }
}
