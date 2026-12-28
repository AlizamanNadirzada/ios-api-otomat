import AutomataKit
import ProtocolMonitor
import XCTest

final class AutomataTests: XCTestCase {
    let rules = try! RuleSet.bundled()

    func testSubsetConstructionAndMinimization() throws {
        // Ders kitabı örneği: "abb" ile biten kelimeler, minimal DFA 4 durumludur.
        let nfa = try NFA(.parse("(a | b)* a b b"), alphabet: ["a", "b"])
        let dfa = nfa.determinized().dfa
        XCTAssertTrue(dfa.accepts(["b", "a", "b", "b"]))
        XCTAssertFalse(dfa.accepts(["a", "b", "b", "a"]))
        let minimal = dfa.minimized().dfa
        XCTAssertEqual(minimal.stateCount, 4)
        XCTAssertTrue(minimal.isEquivalent(to: dfa))
    }

    func testCounterexampleIsShortest() throws {
        let a = try NFA(.parse("a*"), alphabet: ["a", "b"]).determinized().dfa
        let b = try NFA(.parse("a a?"), alphabet: ["a", "b"]).determinized().dfa
        XCTAssertEqual(a.counterexample(to: b), [])
        XCTAssertThrowsError(try NFA(.parse("a c"), alphabet: ["a", "b"]))
        XCTAssertThrowsError(try RegexNode.parse("(a"))
    }

    /// K2'nin düzgün ifadesi ile elle yazılmış otomatı aynı dili tanımalı.
    func testLifecycleRegexMatchesHandWrittenDFA() {
        let sigma = rules.alphabet
        let hand: [[String: Int]] = [
            ["request": 1],
            ["response": 0, "error": 0, "cancel": 0, "unauthorized": 2],
            ["retry": 1, "error": 0, "cancel": 0],
            [:],
        ]
        let own: Set = ["request", "response", "error", "cancel", "unauthorized", "retry"]
        var table = [Int32]()
        for s in 0..<4 { for a in sigma { table.append(Int32(own.contains(a) ? hand[s][a] ?? 3 : s)) } }
        let dfa = DFA(alphabet: sigma, names: ["Boşta", "Bekliyor", "401", "∅"], table: table,
                      start: 0, accepting: [true, false, false, false])
        XCTAssertNil(rules.rules[1].dfa.counterexample(to: dfa))
        XCTAssertEqual(rules.rules[1].dfa.stateCount, 4)
    }

    func testMinimalProductKeepsLanguage() {
        XCTAssertNil(rules.product.dfa.counterexample(to: rules.minimal))
        XCTAssertLessThan(rules.minimal.stateCount, rules.product.dfa.stateCount)
        XCTAssertEqual(rules.minimal.minimized().dfa.stateCount, rules.minimal.stateCount)
    }
}
