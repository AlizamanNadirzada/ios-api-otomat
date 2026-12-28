import DemoNetwork
import ProtocolMonitor
import SwiftUI

struct MonitorView: View {
    @State private var model = MonitorModel()

    var body: some View {
        NavigationStack {
            List {
                Section("Senaryo") {
                    Menu {
                        ForEach(Scenario.allCases) { s in
                            Button(s.title) { Task { await model.run(s) } }
                        }
                    } label: {
                        HStack {
                            Text(model.scenario.title).font(.headline)
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down")
                        }
                    }
                    .disabled(model.isRunning)
                    Text(model.scenario.detail).font(.subheadline).foregroundStyle(.secondary)
                    Button {
                        Task { await model.run(model.scenario) }
                    } label: {
                        Label(model.isRunning ? "Çalışıyor…" : "Çalıştır", systemImage: "play.fill")
                    }
                    .disabled(model.isRunning)
                }

                if !model.snapshot.entries.isEmpty {
                    Section("Hüküm") { VerdictView(model: model) }
                    Section("Otomat durumları") {
                        StateRow(name: "oturum", states: model.snapshot.sessionStates)
                        ForEach(model.snapshot.requests, id: \.id) { StateRow(name: $0.id, states: $0.states) }
                    }
                    Section("Yakalanan olaylar") {
                        ForEach(model.snapshot.entries) { EntryRow(entry: $0) }
                    }
                }
            }
            .navigationTitle("API Otomatı")
        }
    }
}

private struct VerdictView: View {
    let model: MonitorModel

    var body: some View {
        if let v = model.snapshot.violations.first {
            VStack(alignment: .leading, spacing: 6) {
                Label("İhlal: \(v.index + 1). olay (\(v.event.symbol))", systemImage: "xmark.octagon.fill")
                    .foregroundStyle(.red).font(.headline)
                ForEach(MonitorHub.shared.rules.rules.filter { v.ruleIDs.contains($0.id) }, id: \.id) { rule in
                    Text("\(rule.id) \(rule.title)").font(.subheadline.bold())
                    Text(rule.message).font(.subheadline)
                }
                Text("Önceki durum: \(v.stateBefore)").font(.caption).foregroundStyle(.secondary)
            }
        } else if !model.stale.isEmpty {
            Label("Zaman aşımı: \(model.stale.joined(separator: ", ")) yanıt almadı", systemImage: "clock.badge.exclamationmark")
                .foregroundStyle(.orange).font(.headline)
        } else if model.snapshot.verdict == .complete {
            Label("Geçerli iz", systemImage: "checkmark.seal.fill").foregroundStyle(.green).font(.headline)
        } else {
            Label("Henüz belli değil", systemImage: "ellipsis.circle").foregroundStyle(.secondary).font(.headline)
        }
    }
}

private struct StateRow: View {
    let name: String
    let states: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.subheadline.bold())
            Text(zip(["K1", "K2", "K3"], states).map { "\($0): \($1)" }.joined(separator: "   "))
                .font(.caption.monospaced()).foregroundStyle(.secondary)
        }
    }
}

private struct EntryRow: View {
    let entry: MonitorHub.Entry
    var body: some View {
        HStack {
            Text("\(entry.id + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 24)
            Text(entry.event.symbol).font(.body.monospaced())
            Spacer()
            if let id = entry.event.requestID { Text(id).font(.caption).foregroundStyle(.secondary) }
            Image(systemName: entry.violation == nil ? "checkmark" : "xmark.octagon.fill")
                .foregroundStyle(entry.violation == nil ? .green : .red)
                .accessibilityLabel(entry.violation == nil ? "geçerli" : "ihlal")
        }
    }
}
