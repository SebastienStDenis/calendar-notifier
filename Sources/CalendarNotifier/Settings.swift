import Foundation
import NotifierCore
import ServiceManagement

@MainActor
@Observable
final class Settings {
    private(set) var enabledTypes: Set<NotificationType>
    private(set) var collapsedAccounts = Set(UserDefaults.standard.stringArray(forKey: "collapsedAccounts") ?? [])
    private(set) var opensAtLogin = false
    var calendarApp = Settings.savedCalendarApp {
        didSet { UserDefaults.standard.set(calendarApp.rawValue, forKey: "calendarApp") }
    }

    var interfaceStyle = UserDefaults.standard.string(forKey: "interfaceStyle").flatMap(InterfaceStyle.init) ?? .glass {
        didSet { UserDefaults.standard.set(interfaceStyle.rawValue, forKey: "interfaceStyle") }
    }

    // What the menu bar shows next to the icon.
    var showsEvent = isOn("showsEvent") { didSet { UserDefaults.standard.set(showsEvent, forKey: "showsEvent") } }
    var showsEventName = isOn("showsEventName") {
        didSet { UserDefaults.standard.set(showsEventName, forKey: "showsEventName") }
    }

    /// On until it is turned off.
    private static func isOn(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    nonisolated static var savedCalendarApp: CalendarApp {
        UserDefaults.standard.string(forKey: "calendarApp").flatMap(CalendarApp.init) ?? .google
    }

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
