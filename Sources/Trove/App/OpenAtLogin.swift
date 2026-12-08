import Foundation

/// The status menu's "Open at Login" row. It shows the login item's status as the system reports it,
/// read when the menu opens (each opening makes a new one) and again after each change, so a change made
/// in System Settings shows the next time the menu opens (docs/adr/menu-bar-and-settings.md).
@MainActor
final class OpenAtLogin: ObservableObject {
    /// How the row shows the login item.
    enum Presentation: Equatable {
        /// Trove isn't running from an app bundle (a development build): no row.
        case hidden
        /// A switch, on when Trove opens at login.
        case toggle(isOn: Bool)
        /// A row to System Settings, where the user has to allow Trove before it opens at login.
        case needsApproval
        /// A row to System Settings: the last change from the menu didn't take.
        case changeFailed
    }

    @Published private(set) var status: LoginItemStatus
    /// The last change from the row didn't take. Only while this menu is open: the next one reads the
    /// status afresh, so whether Trove opens at login is kept by the system alone.
    @Published private(set) var changeFailed = false

    private let item: any LoginItem
    private let openSystemSettings: () -> Void

    /// `openSystemSettings` leaves the menu for System Settings at Login Items.
    init(item: any LoginItem, openSystemSettings: @escaping () -> Void) {
        self.item = item
        self.openSystemSettings = openSystemSettings
        status = item.status
    }

    var presentation: Presentation {
        switch status {
        case .unavailable: .hidden
        case .needsApproval: .needsApproval
        case .on, .off: changeFailed ? .changeFailed : .toggle(isOn: status == .on)
        }
    }

    /// A click on the row: flips the login item, or, when only System Settings can change it, goes there.
    func click() {
        switch presentation {
        case .hidden:
            return
        case .needsApproval, .changeFailed:
            openSystemSettings()
        case .toggle(let isOn):
            let before = status
            do {
                if isOn {
                    try item.unregister()
                } else {
                    try item.register()
                }
            } catch {
                Log.loginItem.error("couldn't \(isOn ? "unregister" : "register", privacy: .public) the login item: \(String(describing: error), privacy: .public)")
            }
            // Whatever the call said, the switch shows what the system has now.
            status = item.status
            changeFailed = status == before
        }
    }
}
