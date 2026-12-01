import SwiftUI

enum AppRoute: Hashable {
    case manageModels
    case transcriptions
    case shortcuts
    case rewrite
    case polishing
    case dictationSettings
}

@MainActor
final class AppNavigationState: ObservableObject {
    @Published private(set) var currentRoute: AppRoute?

    func show(_ route: AppRoute) {
        if currentRoute == route {
            return
        }
        currentRoute = route
    }

    func goHome() {
        currentRoute = nil
    }
}
