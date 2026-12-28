import Foundation

/// URLSession trafiğini yakalayıp alfabenin sembollerine çeviren URLProtocol.
///
/// Kullanım: `configuration.protocolClasses = [MonitoringURLProtocol.self]`
/// İstek kimliği `X-Request-ID`, tekrar sayısı `X-Retry-Attempt` başlığından okunur.
public final class MonitoringURLProtocol: URLProtocol, @unchecked Sendable {
    public enum Kind: Sendable { case login, refresh, logout, request }

    public struct Settings: Sendable {
        public var hub: MonitorHub
        /// İsteğin gerçekten gönderildiği oturum. Testlerde ve uygulamada sahte sunucuya bağlanır.
        public var forward: URLSession
        /// Yolun hangi tür çağrı olduğunu belirler.
        public var classify: @Sendable (URLRequest) -> Kind

        public init(hub: MonitorHub, forward: URLSession,
                    classify: @escaping @Sendable (URLRequest) -> Kind = MonitoringURLProtocol.defaultKind) {
            self.hub = hub
            self.forward = forward
            self.classify = classify
        }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var current: Settings?
    public static var settings: Settings? {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }

    @Sendable public static func defaultKind(_ request: URLRequest) -> Kind {
        switch request.url?.lastPathComponent {
        case "login": .login
        case "refresh": .refresh
        case "logout": .logout
        default: .request
        }
    }

    public override class func canInit(with request: URLRequest) -> Bool { settings != nil }
    public override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    private let stateLock = NSLock()
    private var finished = false
    private var inner: URLSessionDataTask?
    private var reportsOutcome = true
    private var active: Settings?
    private var kind = Kind.request
    private var requestID: String?

    public override func startLoading() {
        guard let settings = Self.settings else { return }
        active = settings
        kind = settings.classify(request)
        switch kind {
        case .login: break // login olayı ancak sunucu kabul edince oluşur
        case .refresh: reportsOutcome = settings.hub.record("refresh")
        case .logout: settings.hub.record("logout")
        case .request:
            requestID = request.value(forHTTPHeaderField: "X-Request-ID") ?? UUID().uuidString
            let attempt = Int(request.value(forHTTPHeaderField: "X-Retry-Attempt") ?? "") ?? 0
            // Başlangıcı geçersiz olan çağrının sonucu bildirilmez; tek hata iki kez sayılmasın.
            reportsOutcome = settings.hub.record(attempt > 0 ? "retry" : "request", requestID)
        }
        let task = settings.forward.dataTask(with: request) { [weak self] data, response, error in
            self?.finish(data, response as? HTTPURLResponse, error)
        }
        inner = task
        task.resume()
    }

    public override func stopLoading() {
        guard markFinished() else { return }
        inner?.cancel()
        if kind == .request, reportsOutcome { active?.hub.record("cancel", requestID) }
        if kind == .refresh, reportsOutcome { active?.hub.record("refresh_fail") }
    }

    /// Yanıt ile iptal yarışırsa yalnızca ilki olay üretir.
    private func markFinished() -> Bool {
        stateLock.withLock {
            defer { finished = true }
            return !finished
        }
    }

    private func finish(_ data: Data?, _ response: HTTPURLResponse?, _ error: Error?) {
        guard markFinished(), let active else { return }
        let ok = response.map { (200..<300).contains($0.statusCode) } ?? false
        switch kind {
        case .login: if ok { active.hub.record("login") }
        case .refresh: if reportsOutcome { active.hub.record(ok ? "refresh_ok" : "refresh_fail") }
        case .logout: break
        case .request:
            if reportsOutcome {
                active.hub.record(ok ? "response" : response?.statusCode == 401 ? "unauthorized" : "error", requestID)
            }
        }
        guard let response else {
            client?.urlProtocol(self, didFailWithError: error ?? URLError(.unknown))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if let data { client?.urlProtocol(self, didLoad: data) }
        client?.urlProtocolDidFinishLoading(self)
    }
}
