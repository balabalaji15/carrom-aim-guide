import SwiftUI

/// Every push-navigation destination in the app.
enum AppRoute: Hashable {
    case importScreenshot
    case assistant
    case calibration
    case liveAssist
    case aimingSettings
    case appSettings
}

/// Simple navigation coordinator so child views can push without owning the stack.
final class AppRouter: ObservableObject {
    @Published var path: [AppRoute] = []

    func push(_ route: AppRoute) {
        path.append(route)
    }

    func popToRoot() {
        path.removeAll()
    }

    func replaceTop(with route: AppRoute) {
        if path.isEmpty {
            path = [route]
        } else {
            path[path.count - 1] = route
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        NavigationStack(path: $router.path) {
            HomeView()
                .navigationDestination(for: AppRoute.self) { route in
                    switch route {
                    case .importScreenshot:
                        ImportView()
                    case .assistant:
                        AimAssistantView()
                    case .calibration:
                        CalibrationView()
                    case .liveAssist:
                        LiveAssistView()
                    case .aimingSettings:
                        AimingSettingsView()
                    case .appSettings:
                        AppSettingsView()
                    }
                }
        }
        .tint(Theme.lime)
    }
}
