import AppKit
import NotifierCore
import UserNotifications

@MainActor
@Observable
final class Notifications: NSObject, UNUserNotificationCenterDelegate {
    private(set) var isAllowed = true
    private let center = UNUserNotificationCenter.current()

    func start() {
        center.delegate = self
        Task {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            await refreshPermission()
        }
    }

    func refreshPermission() async {
        isAllowed = await center.notificationSettings().authorizationStatus == .authorized
    }

    func show(
        title: String, subtitle: String = "", body: String, notionLink: NotionCalendarLink? = nil, googleURL: URL? = nil
    ) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle = subtitle
        content.body = body
        content.sound = .default
        // Every link is kept, so that changing the calendar app also applies to notifications already shown.
        let links: [String: URL?] = [
            "link": notionLink?.url, "linkWhenHidden": notionLink?.urlWhenHidden, "googleLink": googleURL,
        ]
        content.userInfo = links.compactMapValues { $0?.absoluteString }
        try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        // Notifications that aren't about an event have no links.
        guard !info.isEmpty else { return }
        let link: String?
        switch Settings.savedCalendarApp {
        case .notion:
            let isHidden = NSRunningApplication.runningApplications(withBundleIdentifier: "com.cron.electron")
                .contains { $0.activationPolicy == .accessory }
            link = info[isHidden ? "linkWhenHidden" : "link"] as? String
        case .google: link = info["googleLink"] as? String
        // Finding the event would need access to the Mac's calendars, so this only opens the app.
        case .apple: link = "ical://"
        }
        guard let url = link.flatMap({ URL(string: $0) }) else { return }
        _ = await MainActor.run { NSWorkspace.shared.open(url) }
    }
}
