import Foundation

/// Ağa çıkmadan yanıt üreten sahte sunucu.
public final class MockServer: URLProtocol, @unchecked Sendable {
    public struct Behavior: Sendable {
        /// Sunucunun kabul ettiği erişim anahtarı sürümü. Daha eskisi 401 alır.
        public var requiredToken = 1
        public var refreshFails = false
        /// Yeni anahtarla bile 401 döner (ör. yetkisi kaldırılmış kullanıcı).
        public var alwaysUnauthorized = false
        public var hangs = false
        public var latency: TimeInterval = 0.15
        public var refreshLatency: TimeInterval = 0.4
        public init() {}
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var current = Behavior()
    public static var behavior: Behavior {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }

    public static func session() -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [MockServer.self]
        return URLSession(configuration: c)
    }

    public override class func canInit(with request: URLRequest) -> Bool { true }
    public override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    private let stateLock = NSLock()
    private var stopped = false

    public override func startLoading() {
        let b = Self.behavior
        let path = request.url?.lastPathComponent ?? ""
        if b.hangs, !["login", "logout", "refresh"].contains(path) { return }
        let token = Int(request.value(forHTTPHeaderField: "X-Token") ?? "") ?? 0
        let status: Int
        switch path {
        case "login", "logout": status = 200
        case "refresh": status = b.refreshFails ? 403 : 200
        default: status = b.alwaysUnauthorized || token < b.requiredToken ? 401 : 200
        }
        let delay = path == "refresh" ? b.refreshLatency : b.latency
        if delay == 0 { respond(status) }
        else { DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [weak self] in self?.respond(status) } }
    }

    public override func stopLoading() { stateLock.withLock { stopped = true } }

    private func respond(_ status: Int) {
        guard !stateLock.withLock({ stopped }), let url = request.url else { return }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("{}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
