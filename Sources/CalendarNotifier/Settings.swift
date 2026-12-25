import Foundation
import NotifierCore
import ServiceManagement

@MainActor
@Observable
final class Settings {
    private(set) var enabledTypes: Set<NotificationType>
    private(set) var collapsedAccounts = Set(UserDefaults.standard.stringArray(forKey: "collapsedAccounts") ?? [])
    private(set) var opensAtLogin = false

    init() {
        let off = UserDefaults.standard.stringArray(forKey: "typesTurnedOff") ?? []
        enabledTypes = Set(NotificationType.allCases).subtracting(off.compactMap(NotificationType.init))
        refreshOpensAtLogin()
    }

    func toggle(_ type: NotificationType) {
        enabledTypes.formSymmetricDifference([type])
        let off = Set(NotificationType.allCases).subtracting(enabledTypes)
        UserDefaults.standard.set(off.map(\.rawValue).sorted(), forKey: "typesTurnedOff")
    }

    func toggleCollapsed(_ email: String) {
        collapsedAccounts.formSymmetricDifference([email])
        UserDefaults.standard.set(collapsedAccounts.sorted(), forKey: "collapsedAccounts")
    }

    func refreshOpensAtLogin() { opensAtLogin = SMAppService.mainApp.status == .enabled }

    func setOpensAtLogin(_ isOn: Bool) throws {
        defer { refreshOpensAtLogin() }
        UserDefaults.standard.set(true, forKey: "hasSetOpensAtLogin")
        if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }

    /// Does nothing once the setting has been changed, so that turning it off is never undone.
    func openAtLoginByDefault() {
        if !UserDefaults.standard.bool(forKey: "hasSetOpensAtLogin") { try? setOpensAtLogin(true) }
    }
}
