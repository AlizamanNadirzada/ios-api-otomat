// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ApiOtomat",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "AutomataKit", targets: ["AutomataKit"]),
        .library(name: "ProtocolMonitor", targets: ["ProtocolMonitor"]),
        .library(name: "DemoNetwork", targets: ["DemoNetwork"]),
    ],
    targets: [
        // Saf otomata kuramı: iOS'a ve ağ katmanına bağımlı değildir.
        .target(name: "AutomataKit"),
        // Kurallar, parametrik izleyici ve URLProtocol ile olay yakalama.
        .target(name: "ProtocolMonitor", dependencies: ["AutomataKit"],
                resources: [.process("Resources")]),
        // Örnek istemci, sahte sunucu ve hata senaryoları (uygulama ve testler kullanır).
        .target(name: "DemoNetwork", dependencies: ["ProtocolMonitor"]),
        // Rapordaki tabloları üreten komut satırı aracı.
        .executableTarget(name: "deney", dependencies: ["AutomataKit", "ProtocolMonitor"]),
        .testTarget(name: "ProtocolMonitorTests", dependencies: ["AutomataKit", "ProtocolMonitor", "DemoNetwork"]),
    ]
)
