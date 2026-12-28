import DemoNetwork
import ProtocolMonitor
import XCTest

final class PerformanceTests: XCTestCase {
    /// 100.000 olayın çarpım otomatıyla izlenmesi: süre ve bellek.
    func testMonitorThroughput() throws {
        let rules = try RuleSet.bundled()
        var events = [APIEvent("login")]
        for i in 0..<50_000 { events += [APIEvent("request", "\(i)"), APIEvent("response", "\(i)")] }
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            var m = TraceMonitor(rules)
            for e in events { m.record(e) }
            XCTAssertNil(m.firstViolation)
        }
    }

    /// Aynı isteklerin izleyicisiz ve izleyicili URLSession ile uçtan uca süresi (sunucu gecikmesi 0).
    func testEndToEndOverhead() async throws {
        var behavior = MockServer.Behavior()
        behavior.latency = 0
        behavior.requiredToken = 0
        MockServer.behavior = behavior
        let hub = MonitorHub(rules: try RuleSet.bundled())
        MonitoringURLProtocol.settings = .init(hub: hub, forward: MockServer.session())
        defer { MonitoringURLProtocol.settings = nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MonitoringURLProtocol.self]
        let sessions = [MockServer.session(), URLSession(configuration: configuration)]

        var times: [[Double]] = [[], []]
        for _ in 0..<7 {
            hub.reset()
            hub.record("login")
            for (i, session) in sessions.enumerated() {
                let clock = ContinuousClock()
                let duration = try await clock.measure {
                    for _ in 0..<200 { _ = try await session.data(from: URL(string: "https://api.ornek.test/x")!) }
                }
                times[i].append(Double(duration.components.attoseconds) / 1e12 / 200 + Double(duration.components.seconds) * 1e6 / 200)
            }
            XCTAssertTrue(hub.snapshot().violations.isEmpty)
        }
        let median = times.map { $0.sorted()[3] }
        print(String(format: "UCTANUCA istek başına: izleyicisiz %.0f µs, izleyicili %.0f µs", median[0], median[1]))
    }
}
