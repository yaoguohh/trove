import Foundation
import ServiceManagement

/// Whether Trove opens at login, as the system's login items have it (System Settings › General › Login
/// Items). Trove keeps no copy of its own (ADR 0026).
enum LoginItemStatus: Equatable {
    case on
    case off
    /// Registered, but it won't open at login until the user allows it in System Settings.
    case needsApproval
    /// The system can't find Trove as a login item. So it is outside an app bundle: `swift run`, tests.
    case unavailable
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

    var status: LoginItemStatus {
        switch service.status {
        case .enabled: .on
        case .notRegistered: .off
        case .requiresApproval: .needsApproval
        case .notFound: .unavailable
        @unknown default: .unavailable
        }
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

    /// Outside an app bundle the system reports `notFound`, and nothing is passed on to it: a development
    /// build or a test process never changes this machine's login items.
    private func requireAvailable() throws {
        guard status != .unavailable else { throw LoginItemError.unavailable }
    }
}

enum LoginItemError: Error {
    /// The system can't find Trove as a login item (`LoginItemStatus.unavailable`).
    case unavailable
}
