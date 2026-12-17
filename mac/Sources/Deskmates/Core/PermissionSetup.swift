import Foundation

enum PermissionSetup: String {
    case welcome, accessibility, automation, screen = "screenLast", summary, finished
    static let key = "permissionSetupStep"
    static let attemptsKey = "permissionSetupAttempts"
    static let appsKey = "permissionSetupApps"

    static func initial(saved: String?, existingInstall: Bool) -> Self {
        // In the first wizard screen recording came before automation.
        if saved == "screen" { return .automation }
        if let saved, let step = Self(rawValue: saved) { return step }
        return existingInstall ? .finished : .welcome
    }

    func next(access: Bool, capture: Bool) -> Self {
        switch self {
        case .welcome where !access: return .accessibility
        case .welcome, .accessibility: return .automation
        case .automation: return capture ? .summary : .screen
        case .screen: return .summary
        case .summary, .finished: return .finished
        }
    }
}

/// A drop means the user has tried adding the app. Only the system check can confirm access.
enum PermissionCheck: Equatable {
    case instructions, review, pending, granted

    static func status(granted: Bool, resumed: Bool = false, dropped: Bool = false, checked: Bool = false) -> Self {
        if granted { return .granted }
        if checked { return .pending }
        return resumed || dropped ? .review : .instructions
    }
}
