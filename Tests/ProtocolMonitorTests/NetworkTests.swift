import DemoNetwork
import ProtocolMonitor
import XCTest

/// Olaylar elle verilmez; gerçek URLSession çağrılarından URLProtocol ile yakalanır.
final class NetworkTests: XCTestCase {
    func testEveryScenarioGetsExpectedVerdict() async {
        let hub = MonitorHub(rules: try! RuleSet.bundled())
        for scenario in Scenario.allCases {
            let stale = await scenario.run(hub: hub)
            let result = hub.snapshot()
            let trace = result.entries.map { $0.event.symbol + ($0.event.requestID.map { ":" + $0 } ?? "") }
            print("SENARYO", scenario.rawValue, "|", trace.joined(separator: " "), "|",
                  result.violations.map { "\($0.index):\($0.ruleIDs)" })
            if let rule = scenario.expectedRule {
                XCTAssertEqual(result.violations.first?.ruleIDs.contains(rule), true, scenario.title)
            } else {
                XCTAssertTrue(result.violations.isEmpty, scenario.title)
                XCTAssertEqual(result.verdict, .complete, scenario.title)
            }
            XCTAssertEqual(stale, scenario == .noResponse ? ["profil"] : [], scenario.title)
        }
    }
}
