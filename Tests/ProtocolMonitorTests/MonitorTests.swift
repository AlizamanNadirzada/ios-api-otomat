import ProtocolMonitor
import XCTest

final class MonitorTests: XCTestCase {
    let rules = try! RuleSet.bundled()

    /// "request:a" biçimindeki kısa gösterimi olaylara çevirir.
    private func events(_ text: String) -> [APIEvent] {
        text.split(separator: " ").map {
            let p = $0.split(separator: ":")
            return APIEvent(String(p[0]), p.count > 1 ? String(p[1]) : nil)
        }
    }

    private func check(_ text: String, _ verdict: Verdict, rule: String? = nil, at index: Int? = nil,
                       line: UInt = #line) {
        for minimal in [false, true] {
            var m = TraceMonitor(rules, minimal: minimal, mode: .latch)
            for e in events(text) { m.record(e) }
            XCTAssertEqual(m.verdict, verdict, text, line: line)
            if let index { XCTAssertEqual(m.firstViolation?.index, index, line: line) }
            if let rule, !minimal { XCTAssertEqual(m.firstViolation?.ruleIDs.contains(rule), true, line: line) }
        }
    }

    func testValidTraces() {
        check("login request:a response:a logout", .complete)
        check("login request:a unauthorized:a refresh refresh_ok retry:a response:a logout", .complete)
        check("login request:a unauthorized:a refresh refresh_fail error:a logout", .complete)
        check("login request:a", .open)
    }

    func testConcurrentRequestsShareOneRefresh() {
        check("login request:a request:b unauthorized:a refresh unauthorized:b refresh_ok retry:b retry:a "
              + "response:a response:b logout", .complete)
    }

    func testSessionRule() {
        check("login logout request:a", .violation, rule: "K1", at: 2)
        check("request:a", .violation, rule: "K1", at: 0)
        check("login login", .violation, rule: "K1", at: 1)
    }

    func testLifecycleRule() {
        check("login request:a response:a response:a", .violation, rule: "K2", at: 3)
        check("login request:a response:b", .violation, rule: "K2", at: 2)
    }

    func testRefreshRule() {
        check("login request:a unauthorized:a refresh refresh_fail retry:a", .violation, rule: "K3", at: 5)
        check("login request:a unauthorized:a retry:a", .violation, rule: "K3", at: 3)
        check("login request:a unauthorized:a refresh refresh", .violation, rule: "K3", at: 4)
        check("login request:a unauthorized:a refresh logout refresh_ok", .violation, rule: "K3", at: 5)
        let round = "unauthorized:a refresh refresh_ok retry:a "
        check("login request:a " + round + round + "response:a logout", .complete)
        check("login request:a " + round + round + round, .violation, rule: "K3", at: 13)
    }

    func testRefreshFailureBeforeRequestStartsIsRemembered() {
        // Yeni isteğin örneği, kendisinden önceki oturum olaylarını bilmelidir.
        check("login refresh refresh_fail request:a", .violation, rule: "K3", at: 3)
    }

    func testFinishedRequestsAreForgotten() {
        var m = TraceMonitor(rules)
        m.record(APIEvent("login"))
        for i in 0..<1000 {
            m.record(APIEvent("request", "\(i)"))
            m.record(APIEvent("response", "\(i)"))
        }
        XCTAssertTrue(m.instances.isEmpty)
        XCTAssertNotNil(m.record(APIEvent("response", "5")))
    }

    func testSkipModeContinuesAfterViolation() {
        var m = TraceMonitor(rules)
        for e in events("login request:a response:a response:a") { m.record(e) }
        XCTAssertNotNil(m.firstViolation)
        XCTAssertNil(m.record(APIEvent("request", "b")))
    }
}
