import Foundation
import ProtocolMonitor

struct Trace: Codable {
    var level: Int          // eş zamanlı istek sınırı
    var mutation: String    // yok, silme, takas, tekrar
    var verdict: String     // bağımsız denetleyicinin hükmü
    var index: Int?         // ilk ihlalin yeri
    var events: [APIEvent]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        level = try c.decode(Int.self, forKey: .level)
        mutation = try c.decode(String.self, forKey: .mutation)
        verdict = try c.decode(String.self, forKey: .verdict)
        index = try c.decodeIfPresent(Int.self, forKey: .index)
        events = try c.decode([String].self, forKey: .events).map {
            let p = $0.split(separator: ":")
            return APIEvent(String(p[0]), p.count > 1 ? String(p[1]) : nil)
        }
    }
}

/// Uygulamalarda sık görülen, elle yazılmış bayrak ve sayaç denetimi. Karşılaştırma için.
struct FlagMonitor {
    var loggedIn = false, refreshing = false, pending = 0, failed = false
    mutating func record(_ e: APIEvent) {
        switch e.symbol {
        case "login": loggedIn = true; refreshing = false
        case "logout": loggedIn = false; refreshing = false
        case "request": if !loggedIn { failed = true }; pending += 1
        case "retry": if !loggedIn { failed = true }
        case "unauthorized": break // istek henüz sonuçlanmadı
        case "response", "error", "cancel": pending -= 1; if pending < 0 { failed = true; pending = 0 }
        case "refresh": if refreshing || !loggedIn { failed = true }; refreshing = true
        default: refreshing = false
        }
    }
}

struct Matrix {
    var tp = 0, fp = 0, fn = 0, tn = 0
    mutating func add(expected: Bool, actual: Bool) {
        switch (expected, actual) {
        case (true, true): tp += 1
        case (true, false): fn += 1
        case (false, true): fp += 1
        case (false, false): tn += 1
        }
    }
    static func percent(_ a: Int, _ b: Int) -> String { b == 0 ? "-" : String(format: "%.1f%%", 100 * Double(a) / Double(b)) }
    var line: String {
        "TP=\(tp) FP=\(fp) FN=\(fn) TN=\(tn) tespit=\(Self.percent(tp, tp + fn)) yanlış pozitif=\(Self.percent(fp, fp + tn))"
    }
}

func classify(path: String) throws {
    let rules = try RuleSet.bundled()
    let decoder = JSONDecoder()
    let traces = try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n")
        .map { try decoder.decode(Trace.self, from: Data($0.utf8)) }

    var results: [String: [Int: Matrix]] = [:]
    var classes: [String: [String: Int]] = [:]
    var falseAlarms: [String: (complete: Int, open: Int)] = [:]
    var totals = (complete: 0, open: 0)
    var verdictMismatch = 0, indexMismatch = 0
    for t in traces {
        var ours = TraceMonitor(rules, mode: .latch)
        var small = TraceMonitor(rules, minimal: true, mode: .latch)
        var single = TraceMonitor(rules, mode: .latch)
        var flags = FlagMonitor()
        for e in t.events {
            ours.record(e); small.record(e); flags.record(e)
            single.record(APIEvent(e.symbol)) // istek kimliği yok sayılır
        }
        precondition(ours.verdict == small.verdict && ours.firstViolation?.index == small.firstViolation?.index)
        if ours.verdict.rawValue != t.verdict { verdictMismatch += 1 }
        if ours.firstViolation?.index != t.index { indexMismatch += 1 }
        classes[t.mutation, default: [:]][t.verdict, default: 0] += 1
        let expected = t.verdict == "violation"
        if t.verdict == "complete" { totals.complete += 1 } else if t.verdict == "open" { totals.open += 1 }
        for (name, alarm) in [("parametrik otomat", ours.verdict == .violation), ("tek otomat", single.verdict == .violation),
                              ("bayrak denetimi", flags.failed)] where alarm && !expected {
            if t.verdict == "complete" { falseAlarms[name, default: (0, 0)].complete += 1 }
            else { falseAlarms[name, default: (0, 0)].open += 1 }
        }
        results["parametrik otomat", default: [:]][t.level, default: Matrix()].add(expected: expected, actual: ours.verdict == .violation)
        results["tek otomat", default: [:]][t.level, default: Matrix()].add(expected: expected, actual: single.verdict == .violation)
        results["bayrak denetimi", default: [:]][t.level, default: Matrix()].add(expected: expected, actual: flags.failed)
    }

    print("iz: \(traces.count), olay: \(traces.reduce(0) { $0 + $1.events.count })")
    print("üç değerli hüküm uyuşmazlığı: \(verdictMismatch), ihlal yeri uyuşmazlığı: \(indexMismatch)")
    for (m, c) in classes.sorted(by: { $0.key < $1.key }) {
        print("mutasyon \(m): " + c.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))
    }
    print("yanlış alarmların dağılımı (geçerli: \(totals.complete), henüz belli değil: \(totals.open)):")
    for (name, f) in falseAlarms.sorted(by: { $0.key < $1.key }) { print("  \(name): geçerli \(f.complete), henüz belli değil \(f.open)") }
    for name in ["parametrik otomat", "tek otomat", "bayrak denetimi"] {
        print("\n\(name)")
        for (level, m) in results[name]!.sorted(by: { $0.key < $1.key }) { print("  eşzamanlılık \(level): \(m.line)") }
    }
}
