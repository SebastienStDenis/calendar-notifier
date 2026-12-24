import AppKit
import NotifierCore
import ServiceManagement

@main
@MainActor
final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let notifications = Notifications()
    private var accounts: Accounts?
    private var statusItem: NSStatusItem?
    private var activity: NSObjectProtocol?

    static func main() {
        let delegate = App()
        NSApplication.shared.delegate = delegate
        NSApplication.shared.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { NSApplication.shared.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            accounts = Accounts(client: try Storage.client(), notifications: notifications)
        } catch {
            showAlert("Could not read the Google client file", "Check the file at \(Storage.folder.path)/google-client.json and open the app again.")
            return NSApplication.shared.terminate(nil)
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = Bundle.main.image(forResource: "calendar")
        icon?.isTemplate = true
        icon?.size = NSSize(width: 18, height: 18)
        icon?.accessibilityDescription = "Calendar Notifier"
        item.button?.image = icon
        item.menu = NSMenu()
        item.menu?.delegate = self
        statusItem = item

        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Checking calendars every minute")
        notifications.start()
        Task {
            while true {
                await accounts?.checkAll()
                await notifications.refreshPermission()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !notifications.isAllowed {
            menu.addItem(item("Notifications are off. Open System Settings", #selector(openNotificationSettings)))
            menu.addItem(.separator())
        }
        for account in accounts?.states ?? [] {
            let entry = NSMenuItem(title: account.email, action: nil, keyEquivalent: "")
            entry.submenu = NSMenu()
            entry.submenu?.addItem(
                NSMenuItem(title: accounts?.statusText[account.email] ?? "Not checked yet", action: nil, keyEquivalent: ""))
            if accounts?.needsSignIn(account.email) == true {
                entry.submenu?.addItem(item("Sign in again", #selector(addAccount)))
            }
            entry.submenu?.addItem(.separator())
            entry.submenu?.addItem(.sectionHeader(title: "Calendars"))
            for calendar in account.calendars {
                entry.submenu?.addItem(checkbox(
                    calendar.name, #selector(toggleCalendar), value: [account.email, calendar.id], isOn: calendar.isOn))
            }
            entry.submenu?.addItem(.separator())
            entry.submenu?.addItem(item("Remove account", #selector(removeAccount), value: account.email))
            menu.addItem(entry)
        }
        menu.addItem(item("Add Google account", #selector(addAccount)))
        menu.addItem(.separator())

        let types = NSMenuItem(title: "Notify me about", action: nil, keyEquivalent: "")
        types.submenu = NSMenu()
        for type in NotificationType.allCases {
            if type == .organizedByMe { types.submenu?.addItem(.separator()) }
            types.submenu?.addItem(checkbox(
                type.label, #selector(toggleType), value: type.rawValue, isOn: Storage.enabledTypes.contains(type)))
        }
        menu.addItem(types)
        menu.addItem(item("Send a test notification", #selector(sendTest)))
        menu.addItem(item("Open at login", #selector(toggleOpenAtLogin), isOn: SMAppService.mainApp.status == .enabled))
        menu.addItem(.separator())
        menu.addItem(item("Quit", #selector(quit)))
    }

    private func item(_ title: String, _ action: Selector, value: Any? = nil, isOn: Bool = false) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = value
        item.state = isOn ? .on : .off
        return item
    }

    /// A menu closes when a normal item is clicked, but stays open for a control inside it.
    private func checkbox(_ title: String, _ action: Selector, value: Any, isOn: Bool) -> NSMenuItem {
        let button = NSButton(checkboxWithTitle: title, target: self, action: action)
        button.font = .menuFont(ofSize: 0)
        button.state = isOn ? .on : .off
        button.sizeToFit()
        button.setFrameOrigin(NSPoint(x: 14, y: 3))
        let row = NSView(frame: NSRect(x: 0, y: 0, width: button.frame.width + 28, height: button.frame.height + 6))
        row.addSubview(button)

        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.representedObject = value
        item.view = row
        return item
    }

    @objc private func addAccount() {
        Task {
            do {
                try await accounts?.signIn()
            } catch SignInError.cancelled {
            } catch {
                showAlert("Could not sign in", error.localizedDescription)
            }
        }
    }

    @objc private func removeAccount(_ sender: NSMenuItem) {
        if let email = sender.representedObject as? String { accounts?.remove(email) }
    }

    @objc private func toggleCalendar(_ sender: NSButton) {
        guard let ids = sender.enclosingMenuItem?.representedObject as? [String] else { return }
        do {
            try accounts?.toggleCalendar(ids[1], email: ids[0])
        } catch {
            showAlert("Could not save this setting", error.localizedDescription)
        }
        Task { await accounts?.checkAll() }
    }

    @objc private func toggleType(_ sender: NSButton) {
        guard let type = (sender.enclosingMenuItem?.representedObject as? String).flatMap(NotificationType.init) else { return }
        Storage.enabledTypes.formSymmetricDifference([type])
    }

    @objc private func sendTest() {
        guard notifications.isAllowed else {
            return showAlert("Notifications are off", "Turn them on for Calendar Notifier in System Settings.")
        }
        Task {
            if await accounts?.showTest() != true {
                showAlert("No event to test with", "Add an account that has an upcoming event that does not repeat.")
            }
        }
    }

    @objc private func toggleOpenAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            showAlert("Could not change this setting", error.localizedDescription)
        }
    }

    @objc private func openNotificationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
    }

    @objc private func quit() { NSApplication.shared.terminate(nil) }

    private func showAlert(_ title: String, _ text: String) {
        statusItem?.menu?.cancelTracking()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApplication.shared.activate()
        alert.runModal()
    }
}
