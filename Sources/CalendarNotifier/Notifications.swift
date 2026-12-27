import AppKit
import NotifierCore
import UserNotifications

@MainActor
@Observable
final class Notifications: NSObject, UNUserNotificationCenterDelegate {
    private(set) var isAllowed = true
    /// Saved, so that restarting the app does not bring the dot back.
    private var isOffSeen = UserDefaults.standard.bool(forKey: "notificationsOffSeen") {
        didSet { UserDefaults.standard.set(isOffSeen, forKey: "notificationsOffSeen") }
    }
    private let center = UNUserNotificationCenter.current()

    /// Until you open the menu, which shows how to turn them on.
    var isOffUnseen: Bool { !isAllowed && !isOffSeen }

    func markOffSeen() {
        if isOffUnseen { isOffSeen = true }
    }

    func start() {
        center.delegate = self
        Task {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            await refreshPermission()
        }
    }

    func refreshPermission() async {
        isAllowed = await center.notificationSettings().authorizationStatus == .authorized
        // Turning them off again is news.
        if isAllowed, isOffSeen { isOffSeen = false }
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
        let link: String?
        switch Settings.savedCalendarApp {
        case .notion:
            link = info[NotionCalendarLink.isAppHidden ? "linkWhenHidden" : "link"] as? String
        case .google: link = info["googleLink"] as? String
        }
        guard let url = link.flatMap({ URL(string: $0) }) else { return }
        _ = await MainActor.run { NSWorkspace.shared.open(url) }
    }
}
