import SwiftUI

enum Appearance: String {
    case system, light, dark

    /// Set on the window rather than with `preferredColorScheme`, so open sheets and alerts change too.
    @MainActor
    func apply(to scene: UIWindowScene?) {
        let style: UIUserInterfaceStyle = switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
        scene?.windows.forEach { $0.overrideUserInterfaceStyle = style }
    }
}
