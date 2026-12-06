import SwiftUI
import UIKit

@main
struct LuxMeterApp: App {
    @StateObject private var engine = LuxMeterEngine()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView(engine: engine, store: engine.calibrationStore)
                .preferredColorScheme(.light)
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .active:
                        UIApplication.shared.isIdleTimerDisabled = true
                        engine.start()
                    case .inactive:
                        break
                    case .background:
                        UIApplication.shared.isIdleTimerDisabled = false
                        engine.stop()
                    @unknown default:
                        break
                    }
                }
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = true
                    engine.start()
                }
        }
    }
}
