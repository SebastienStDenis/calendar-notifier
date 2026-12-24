import AppKit
import SwiftUI

@main
struct CalendarNotifierApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            if let accounts = delegate.accounts {
                Panel(accounts: accounts, notifications: delegate.notifications, settings: delegate.settings)
            }
        } label: {
            Image(nsImage: Self.icon).accessibilityLabel("Calendar Notifier")
        }
        .menuBarExtraStyle(.window)
    }

    private static let icon: NSImage = {
        let icon = Bundle.main.image(forResource: "calendar") ?? NSImage()
        icon.isTemplate = true
        icon.size = NSSize(width: 18, height: 18)
        return icon
    }()
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let notifications = Notifications()
    let settings = Settings()
    private(set) lazy var accounts = (try? Storage.client()).map {
        Accounts(client: $0, notifications: notifications, settings: settings)
    }
    private var activity: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let accounts else {
            showAlert("Could not read the Google client file", "Check the file at \(Storage.folder.path)/google-client.json and open the app again.")
            return NSApplication.shared.terminate(nil)
        }
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Checking calendars every minute")
        notifications.start()
        Task {
            while true {
                await accounts.checkAll()
                await notifications.refreshPermission()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
}

@MainActor
func showAlert(_ title: String, _ text: String) {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = text
    NSApplication.shared.activate()
    alert.runModal()
}
