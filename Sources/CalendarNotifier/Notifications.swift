import AppKit
import NotifierCore
import UserNotifications

@MainActor
@Observable
final class Notifications: NSObject, UNUserNotificationCenterDelegate {
    /// What a check can change.
    private struct Checked {
        var isAllowed = true
        /// Saved, so that restarting the app does not bring the message and the dot back.
        var isOffDismissed = UserDefaults.standard.bool(forKey: "notificationsOffDismissed") {
            didSet { UserDefaults.standard.set(isOffDismissed, forKey: "notificationsOffDismissed") }
        }
        var isOffReopened = false
    }

    private var results = Results(Checked())
    /// Looked up when needed, because it crashes in tests, which do not run in an app.
    private var center: UNUserNotificationCenter { .current() }

    func holdResults() { results.hold() }

    func releaseResults() { results.release() }

    var isAllowed: Bool { results.shown.isAllowed }

    /// From when they are turned off until you dismiss the message about it.
    var isOffUndismissed: Bool { !isAllowed && !results.shown.isOffDismissed }

    /// The message in the menu. Bringing it back does not bring back the dot.
    var explainsOff: Bool { !isAllowed && (!results.shown.isOffDismissed || results.shown.isOffReopened) }

    func dismissOff() {
        results.latest.isOffDismissed = true
        results.latest.isOffReopened = false
        results.release()
    }

    func explainOff() {
        results.latest.isOffReopened = true
        results.release()
    }

    func start() {
        center.delegate = self
        Task {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            await refreshPermission()
        }
    }

    func refreshPermission() async {
        results.latest.isAllowed = await center.notificationSettings().authorizationStatus == .authorized
        // Turning them off again is news.
        if results.latest.isAllowed, results.latest.isOffDismissed {
            results.latest.isOffDismissed = false
            results.latest.isOffReopened = false
        }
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
