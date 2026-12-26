import AppKit
import NotifierCore
import SwiftUI

@main
struct CalendarNotifierApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            Panel(
                accounts: delegate.accounts, clock: delegate.clock, gitHub: delegate.gitHub,
                notifications: delegate.notifications, settings: delegate.settings, updates: delegate.updates)
        } label: {
            let now = delegate.clock.now
            HStack {
                MenuBarIcon(
                    needsAction: !delegate.notifications.isAllowed || delegate.accounts.needSignIn
                        || delegate.gitHub.needsSignIn || delegate.updates.isUnseen,
                    isBusy: delegate.settings.showsBusy && delegate.gitHub.isBusy)
                if delegate.settings.showsEvent, let event = Agenda(delegate.accounts.upcomingEvents, now: now).menuBarEvent {
                    // The menu bar ignores the spacing of the stack.
                    Text(" " + event.menuBarText(at: now, showsTitle: delegate.settings.showsEventName))
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarIcon: View {
    let needsAction: Bool
    let isBusy: Bool

    var body: some View {
        Image(nsImage: needsAction || isBusy ? Self.marked(needsAction: needsAction, isBusy: isBusy) : Self.plain)
            .accessibilityLabel(
                "Calendar Notifier" + (needsAction ? ", needs your attention" : "") + (isBusy ? ", busy on GitHub" : ""))
    }

    private static let plain: NSImage = {
        let icon = Bundle.main.image(forResource: "calendar") ?? NSImage()
        icon.isTemplate = true
        icon.size = NSSize(width: 18, height: 18)
        return icon
    }()

    /// The door is part of the image because the menu bar ignores the size of text.
    private static func marked(needsAction: Bool, isBusy: Bool) -> NSImage {
        let door = NSAttributedString(string: "🚪", attributes: [.font: NSFont.systemFont(ofSize: 12.5)])
        let doorX = plain.size.width - 1
        // Leaves out the empty space on the right of the emoji, so that both sides have the same margin.
        let size = NSSize(width: isBusy ? doorX + door.size().width - 3 : plain.size.width, height: plain.size.height)
        return NSImage(size: size, flipped: false) { rect in
            plain.draw(in: NSRect(origin: .zero, size: plain.size))
            NSColor.labelColor.set()
            rect.fill(using: .sourceIn)
            if needsAction {
                NSColor.systemRed.setFill()
                NSBezierPath(ovalIn: NSRect(x: 10.5, y: 1.5, width: 6, height: 6)).fill()
            }
            if isBusy { door.draw(at: NSPoint(x: doorX, y: (rect.height - door.size().height) / 2)) }
            return true
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let clock = Clock()
    let notifications = Notifications()
    let settings = Settings()
    let updates = Updates()
    private(set) lazy var accounts = Accounts(notifications: notifications, settings: settings)
    private(set) lazy var gitHub = GitHub(accounts: accounts)
    private var activity: NSObjectProtocol?

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where !accounts.finishSignIn(url) {
            showAlert("This sign-in link is not active", "If your account is not in the Calendar Notifier menu, add it again.")
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Storage.removeCache()
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Checking calendars every minute")
        notifications.start()
        Task { await clock.run() }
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
        Task {
            while true {
                try? await updates.check()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }
}
