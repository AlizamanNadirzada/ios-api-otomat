import SwiftUI

@main
struct DemoApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                MonitorView().tabItem { Label("İzleyici", systemImage: "waveform.path.ecg") }
                AutomataView().tabItem { Label("Otomatlar", systemImage: "point.3.connected.trianglepath.dotted") }
                TraceView().tabItem { Label("İz Dene", systemImage: "character.cursor.ibeam") }
            }
        }
    }
}
