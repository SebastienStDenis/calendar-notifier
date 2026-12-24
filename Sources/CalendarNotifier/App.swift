import AppKit
import SwiftUI

@main
struct CalendarNotifierApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            if let accounts = delegate.accounts, let gitHub = delegate.gitHub {
                Panel(accounts: accounts, gitHub: gitHub, notifications: delegate.notifications, settings: delegate.settings)
            }
        } label: {
            MenuBarIcon(needsAction: !delegate.notifications.isAllowed || delegate.accounts?.needSignIn == true
                || delegate.gitHub?.needsNewToken == true)
            if delegate.gitHub?.busyStatus != nil { Text("🚪").accessibilityLabel("Busy on GitHub") }
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarIcon: View {
    let needsAction: Bool

    var body: some View {
        Image(nsImage: needsAction ? Self.redDot : Self.plain)
            .accessibilityLabel(needsAction ? "Calendar Notifier, needs your attention" : "Calendar Notifier")
    }

    private static let plain: NSImage = {
        let icon = Bundle.main.image(forResource: "calendar") ?? NSImage()
        icon.isTemplate = true
        icon.size = NSSize(width: 18, height: 18)
        return icon
    }()

    private static let redDot = NSImage(size: plain.size, flipped: false) { rect in
        plain.draw(in: rect)
        NSColor.labelColor.set()
        rect.fill(using: .sourceIn)
        NSColor.systemRed.setFill()
        NSBezierPath(ovalIn: NSRect(x: 10.5, y: 1.5, width: 6, height: 6)).fill()
        return true
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let notifications = Notifications()
    let settings = Settings()
    private(set) lazy var accounts = (try? Storage.client()).map {
        Accounts(client: $0, notifications: notifications, settings: settings)
    }
    private(set) lazy var gitHub = accounts.map { GitHub(accounts: $0) }
    private var activity: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let accounts, let gitHub else {
            showAlert("Could not read the Google client file", "Check the file at \(Storage.folder.path)/google-client.json and open the app again.")
            return NSApplication.shared.terminate(nil)
        }
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Checking calendars every minute")
        notifications.start()
        Task {
            while true {
                await accounts.checkAll()
                await gitHub.sync()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        Task {
            while true {
                await notifications.refreshPermission()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}
