import Foundation
import ProtocolMonitor

public enum Scenario: String, CaseIterable, Identifiable, Sendable {
    case normal, refresh, afterLogout, duplicate, retryAfterFail, retryLimit, parallelRefresh, noResponse

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .normal: "Normal akış"
        case .refresh: "Eş zamanlı 401 ve tek refresh"
        case .afterLogout: "Logout sonrası istek"
        case .duplicate: "Çift yanıt"
        case .retryAfterFail: "refresh_fail sonrası retry"
        case .retryLimit: "Retry sınırının aşılması"
        case .parallelRefresh: "Aynı anda iki refresh"
        case .noResponse: "Yanıtı gelmeyen istek"
        }
    }

    public var detail: String {
        switch self {
        case .normal: "login, iki paralel istek, logout."
        case .refresh: "Üç istek 401 alır, tek yenilemeyi bekler ve yeniden denenir."
        case .afterLogout: "Oturum kapandıktan sonra unutulmuş bir istek gönderilir."
        case .duplicate: "İstemci aynı isteğin sonucunu iki kez bildirir."
        case .retryAfterFail: "Yenileme reddedilir, istemci yine de tekrar dener."
        case .retryLimit: "Sunucu hep 401 döner, istemci sınırı uygulamaz."
        case .parallelRefresh: "İki 401, iki ayrı yenileme başlatır."
        case .noResponse: "Sunucu yanıt vermez; zaman aşımı raporlar."
        }
    }

    /// İhlal edilmesi beklenen kural; geçerli senaryolarda nil.
    public var expectedRule: String? {
        switch self {
        case .normal, .refresh, .noResponse: nil
        case .afterLogout: "K1"
        case .duplicate: "K2"
        case .retryAfterFail, .retryLimit, .parallelRefresh: "K3"
        }
    }

    /// Senaryoyu gerçek URLSession çağrılarıyla yürütür. Dönen liste zaman aşımına uğrayan isteklerdir.
    @discardableResult
    public func run(hub: MonitorHub) async -> [String] {
        hub.reset()
        var behavior = MockServer.Behavior()
        var bugs: APIClient.Bugs = []
        switch self {
        case .refresh: behavior.requiredToken = 2
        case .duplicate: bugs = .deliversTwice
        case .retryAfterFail: behavior.requiredToken = 2; behavior.refreshFails = true; bugs = .retryAfterFailedRefresh
        case .retryLimit: behavior.alwaysUnauthorized = true; bugs = .ignoresRetryLimit
        case .parallelRefresh: behavior.requiredToken = 2; bugs = .parallelRefresh
        case .noResponse: behavior.hangs = true
        case .normal, .afterLogout: break
        }
        MockServer.behavior = behavior
        let client = APIClient(hub: hub, bugs: bugs)
        var stale: [String] = []

        try? await client.login()
        switch self {
        case .normal:
            await together(client, ["profil", "sepet"])
        case .refresh:
            await together(client, ["profil", "sepet", "siparis"])
        case .parallelRefresh:
            await together(client, ["profil", "sepet"])
        case .afterLogout:
            await together(client, ["profil"])
            try? await client.logout()
            await together(client, ["sepet"])
            return []
        case .duplicate, .retryAfterFail, .retryLimit:
            await together(client, ["profil"])
        case .noResponse:
            let task = Task { try await client.get("profil", id: "profil") }
            try? await Task.sleep(for: .seconds(1.5))
            stale = hub.staleRequests(olderThan: 1)
            task.cancel()
            _ = await task.result
        }
        try? await client.logout()
        return stale
    }

    private func together(_ client: APIClient, _ paths: [String]) async {
        await withTaskGroup(of: Void.self) { group in
            for path in paths { group.addTask { try? await client.get(path, id: path) } }
        }
    }
}
