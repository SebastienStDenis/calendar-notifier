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
                    needsAction: delegate.notifications.isOffUndismissed || delegate.accounts.needSignIn
                        || delegate.gitHub.needsSignIn || delegate.updates.isUnseen,
                    hasWarning: delegate.gitHub.hasUnseenRestriction, isBusy: delegate.gitHub.isBusy)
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
    let hasWarning: Bool
    let isBusy: Bool

    var body: some View {
        // Only one dot fits, and the red one asks you to do something.
        Image(nsImage: needsAction ? Self.needsActionIcon : hasWarning ? Self.warningIcon : isBusy ? Self.busyIcon : Self.plain)
            .accessibilityLabel(
                "Calendar Notifier" + (needsAction || hasWarning ? ", needs your attention" : "")
                    + (isBusy ? ", busy on GitHub" : ""))
    }

    private static let plain: NSImage = {
        let icon = Bundle.main.image(forResource: "calendar") ?? NSImage()
        icon.isTemplate = true
        icon.size = NSSize(width: 18, height: 18)
        return icon
    }()

    private static let needsActionIcon = withDot(WarningDot.red.color)

    private static let warningIcon = withDot(WarningDot.yellow.color)

    /// The brown of the door emoji in the GitHub status.
    private static let busyIcon = withDot(NSColor(srgbRed: 0x95 / 255, green: 0x59 / 255, blue: 0x39 / 255, alpha: 1))

    private static func withDot(_ color: NSColor) -> NSImage {
        NSImage(size: plain.size, flipped: false) { rect in
            plain.draw(in: rect)
            NSColor.labelColor.set()
            rect.fill(using: .sourceIn)
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: 10.5, y: 1.5, width: 6, height: 6)).fill()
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
            showAlert("Could not finish signing in to Google", "Try again from the Calendar Notifier menu.")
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
