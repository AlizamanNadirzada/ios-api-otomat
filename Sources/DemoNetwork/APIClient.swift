import Foundation
import ProtocolMonitor

/// Token yenileyen küçük bir API istemcisi. `bugs` ile gerçek projelerde görülen
/// kullanım hataları bilerek açılabilir.
public actor APIClient {
    public struct Bugs: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        /// refresh başarısız olsa da isteği yeniden dener.
        public static let retryAfterFailedRefresh = Bugs(rawValue: 1)
        /// Retry sınırını uygulamaz.
        public static let ignoresRetryLimit = Bugs(rawValue: 2)
        /// Her 401 kendi refresh çağrısını başlatır.
        public static let parallelRefresh = Bugs(rawValue: 4)
        /// Tamamlanma bildirimi iki kez çağrılır.
        public static let deliversTwice = Bugs(rawValue: 8)
    }
    public enum APIError: Error { case unauthorized, server(Int) }

    private let session: URLSession
    private let hub: MonitorHub
    private let bugs: Bugs
    private let maxRetry = 2
    private var token = 0
    private var refreshTask: Task<Bool, Never>?
    private let base = URL(string: "https://api.ornek.test")!

    public init(hub: MonitorHub, bugs: Bugs = []) {
        MonitoringURLProtocol.settings = .init(hub: hub, forward: MockServer.session())
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [MonitoringURLProtocol.self]
        session = URLSession(configuration: c)
        self.hub = hub
        self.bugs = bugs
    }

    public func login() async throws {
        _ = try await send("login")
        token = 1
    }

    /// Yerel anahtar bilerek silinmez: logout sonrası gönderilen istek sunucuda başarılı
    /// görünür ve hata ancak izleyiciyle fark edilir.
    public func logout() async throws {
        _ = try await send("logout")
    }

    public func get(_ path: String, id: String) async throws {
        var attempt = 0
        while true {
            let status = try await send(path, id: id, attempt: attempt)
            if status == 200 {
                if bugs.contains(.deliversTwice) { hub.record("response", id) }
                return
            }
            guard status == 401 else { throw APIError.server(status) }

            let limit = bugs.contains(.ignoresRetryLimit) ? maxRetry + 1
                : bugs.contains(.retryAfterFailedRefresh) ? 1 : maxRetry
            let mayRetry = attempt < limit
            var refreshed = false
            if mayRetry { refreshed = await refresh() }
            let forced = bugs.contains(.retryAfterFailedRefresh) && attempt == 0
            guard mayRetry, refreshed || forced else {
                // 401 ağ açısından bitti; çağırana dönen son hatayı yalnızca istemci bilir.
                hub.record("error", id)
                throw APIError.unauthorized
            }
            attempt += 1
        }
    }

    /// Eş zamanlı 401'ler aynı yenilemeyi bekler (single-flight).
    private func refresh() async -> Bool {
        if bugs.contains(.parallelRefresh) { return await performRefresh() }
        if let refreshTask { return await refreshTask.value }
        let task = Task { await performRefresh() }
        refreshTask = task
        return await task.value
    }

    private func performRefresh() async -> Bool {
        let ok = (try? await send("refresh")) == 200
        if ok { token += 1 }
        refreshTask = nil
        return ok
    }

    private func send(_ path: String, id: String? = nil, attempt: Int = 0) async throws -> Int {
        var request = URLRequest(url: base.appending(path: path))
        request.setValue("\(token)", forHTTPHeaderField: "X-Token")
        if let id { request.setValue(id, forHTTPHeaderField: "X-Request-ID") }
        if attempt > 0 { request.setValue("\(attempt)", forHTTPHeaderField: "X-Retry-Attempt") }
        let (_, response) = try await session.data(for: request)
        return (response as! HTTPURLResponse).statusCode
    }
}
