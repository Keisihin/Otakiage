import SwiftUI

@main
struct OtakiageApp: App {
    @StateObject private var sound = FireSound()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(sound)
                .task { sound.reconcile() }
                .onChange(of: scenePhase) { _, phase in
                    // Returning to the app retries playback; inactivity never mutes it.
                    if phase == .active { sound.reconcile() }
                }
        }
    }
}
