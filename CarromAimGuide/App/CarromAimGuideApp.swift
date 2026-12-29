import SwiftUI

@main
struct CarromAimGuideApp: App {
    @StateObject private var settingsStore = SettingsStore()
    @StateObject private var session = AimSession()
    @StateObject private var router = AppRouter()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settingsStore)
                .environmentObject(session)
                .environmentObject(router)
                .preferredColorScheme(.dark)
                .tint(Theme.lime)
        }
    }
}
