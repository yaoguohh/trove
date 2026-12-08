import Foundation
import ServiceManagement

/// Whether Trove opens at login, as the system's login items have it (System Settings › General › Login
/// Items). Trove keeps no copy of its own (docs/adr/menu-bar-and-settings.md).
enum LoginItemStatus: Equatable {
    case on
    case off
    /// Registered, but it won't open at login until the user allows it in System Settings.
    case needsApproval
    /// Trove isn't running from an app bundle (`swift run`, tests), so it can't be a login item.
    case unavailable
}

extension LoginItemStatus {
    /// The status the system reports for Trove running from its app bundle.
    init(_ status: SMAppService.Status) {
        switch status {
        case .enabled: self = .on
        // The system has never seen Trove as a login item: it hasn't been turned on yet.
        case .notRegistered, .notFound: self = .off
        case .requiresApproval: self = .needsApproval
        @unknown default: self = .unavailable
        }
    }
}

/// Trove as a login item. `SystemLoginItem` is the system's; tests pass their own, so they never touch
/// this machine's login items.
@MainActor
protocol LoginItem {
    var status: LoginItemStatus { get }
    func register() throws
    func unregister() throws
    /// Opens System Settings at Login Items, where the user can change what the menu can't.
    func openSystemSettings()
}

/// Trove itself as a login item (`SMAppService.mainApp`): the only code that touches the system's login
/// items, made once by `AppDelegate`.
@MainActor
final class SystemLoginItem: LoginItem {
    private let service = SMAppService.mainApp
    /// Only an app can be a login item. The system's status can't tell: it reports `notFound` both
    /// outside an app bundle and for an app it has never registered (docs/adr/menu-bar-and-settings.md).
    private let inAppBundle = Bundle.main.bundleURL.pathExtension == "app"

    var status: LoginItemStatus {
        guard inAppBundle else { return .unavailable }
        return LoginItemStatus(service.status)
    }

    func register() throws {
        try requireAvailable()
        try service.register()
    }

    func unregister() throws {
        try requireAvailable()
        try service.unregister()
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// Outside an app bundle nothing is passed on to the system: a development build or a test process
    /// never changes this machine's login items.
    private func requireAvailable() throws {
        guard status != .unavailable else { throw LoginItemError.unavailable }
    }
}

enum LoginItemError: Error {
    /// Trove isn't running from an app bundle (`LoginItemStatus.unavailable`).
    case unavailable
}
