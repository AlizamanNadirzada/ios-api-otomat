import AutomataKit
import Darwin
import Foundation
import ProtocolMonitor

/// Karşılaştırma için: çarpım almadan, üç kuralın ayrı ayrı yürütülmesi.
struct SeparateMonitor {
    let rules: RuleSet
    let index: [String: Int]
    var base: [Int]
    var instances: [String: [Int]] = [:]
    var violations = 0
    init(_ rules: RuleSet) {
        self.rules = rules
        index = Dictionary(uniqueKeysWithValues: rules.alphabet.enumerated().map { ($1, $0) })
        base = rules.rules.map(\.dfa.start)
    }
    func step(_ s: [Int], _ a: Int) -> [Int]? {
        var n = s
        for i in rules.rules.indices {
            let d = rules.rules[i].dfa
            n[i] = d.step(s[i], a)
            if d.isTrap[n[i]] { return nil }
        }
        return n
    }
    mutating func record(_ e: APIEvent) {
        let a = index[e.symbol]!
        if rules.sessionEvents.contains(e.symbol) {
            guard let next = step(base, a) else { violations += 1; return }
            base = next
            for (id, s) in instances { let n = step(s, a); instances[id] = n == base ? nil : n }
        } else {
            guard let next = step(instances[e.requestID!] ?? base, a) else { violations += 1; return }
            instances[e.requestID!] = next == base ? nil : next
        }
    }
}

func median(_ v: [Double]) -> Double { v.sorted()[v.count / 2] }
func nanoseconds(_ body: () -> Void) -> Double {
    let t = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    body()
    return Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - t)
}
func heapBytes() -> Int {
    var s = malloc_statistics_t()
    malloc_zone_statistics(nil, &s)
    return s.size_in_use
}

func benchmark() throws {
    let rules = try RuleSet.bundled()
    var sink = 0

    // Yarısı 401 alıp tekrar denenen, 16'lı gruplar hâlinde iç içe geçmiş istekler.
    var events = [APIEvent("login")]
    var serial = 0
    while events.count < 100_000 {
        let ids = (0..<16).map { _ in serial += 1; return "istek-\(serial)" }
        events += ids.map { APIEvent("request", $0) }
        events += ids.prefix(8).map { APIEvent("unauthorized", $0) }
        events += [APIEvent("refresh"), APIEvent("refresh_ok")]
        events += ids.prefix(8).map { APIEvent("retry", $0) }
        events += ids.map { APIEvent("response", $0) }
    }
    let count = Double(events.count)
    var times: [String: [Double]] = [:]
    for _ in 0..<11 { // değişkenler dönüşümlü ölçülür
        times["ayrı", default: []].append(nanoseconds {
            var m = SeparateMonitor(rules)
            for e in events { m.record(e) }
            precondition(m.violations == 0)
        } / count)
        for minimal in [false, true] {
            times[minimal ? "minimal" : "çarpım", default: []].append(nanoseconds {
                var m = TraceMonitor(rules, minimal: minimal)
                for e in events { m.record(e) }
                precondition(m.firstViolation == nil)
            } / count)
        }
        // Sözlük ve dizgi maliyeti olmadan yalnızca tablo adımı.
        for (name, dfa) in [("adım çarpım", rules.product.dfa), ("adım minimal", rules.minimal)] {
            let word = events.map { dfa.alphabet.firstIndex(of: $0.symbol)! }
            let k = dfa.alphabet.count
            times[name, default: []].append(nanoseconds {
                dfa.table.withUnsafeBufferPointer { t in
                    var s = dfa.start
                    for _ in 0..<20 { for a in word { s = Int(t[s * k + a]) } }
                    sink += s
                }
            } / (count * 20))
        }
    }
    print("## Olay başına süre (ns), \(events.count) olay, 11 tekrar: ortanca [en küçük – en büyük]")
    for (name, v) in times.sorted(by: { $0.key < $1.key }) {
        print(name, String(format: "%.2f [%.2f – %.2f]", median(v), v.min()!, v.max()!), separator: " | ")
    }

    print("\n## Açık istek sayısı")
    print("açık istek | otomat | bayt/istek | istek olayı ns | oturum olayı µs")
    for n in [100, 1_000, 10_000, 100_000] {
        for minimal in [false, true] {
            let ids = (0..<n).map { "istek-\($0)" }
            var m = TraceMonitor(rules, minimal: minimal)
            m.record(APIEvent("login"))
            let before = heapBytes()
            for id in ids { m.record(APIEvent("request", id)) }
            let bytes = Double(heapBytes() - before) / Double(n)

            let sample = (0..<2_000).map { ids[$0 * 7919 % n] }
            var request: [Double] = [], session: [Double] = []
            for _ in 0..<7 {
                request.append(nanoseconds {
                    for id in sample {
                        m.record(APIEvent("response", id))
                        m.record(APIEvent("request", id))
                    }
                } / Double(sample.count * 2))
                session.append(nanoseconds {
                    m.record(APIEvent("refresh"))
                    m.record(APIEvent("refresh_ok"))
                } / 2_000)
            }
            precondition(m.firstViolation == nil && m.instances.count == n)
            print(n, minimal ? "minimal" : "çarpım", String(format: "%.0f | %.0f | %.1f", bytes, median(request), median(session)),
                  separator: " | ")
        }
    }
    if sink == .min { print(sink) }
}
