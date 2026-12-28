import DemoNetwork
import Observation
import ProtocolMonitor

@MainActor @Observable
final class MonitorModel {
    private(set) var snapshot: MonitorHub.Snapshot
    private(set) var scenario = Scenario.normal
    private(set) var isRunning = false
    private(set) var stale: [String] = []
    private let hub = MonitorHub.shared

    init() {
        snapshot = hub.snapshot()
        hub.onChange { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
    }

    private func refresh() { snapshot = hub.snapshot() }

    func run(_ scenario: Scenario) async {
        guard !isRunning else { return }
        self.scenario = scenario
        isRunning = true
        stale = []
        stale = await scenario.run(hub: hub)
        refresh()
        isRunning = false
    }
}
