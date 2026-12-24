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

    func show(title: String, subtitle: String = "", body: String, link: URL? = nil) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle = subtitle
        content.body = body
        content.sound = .default
        if let link { content.userInfo = ["link": link.absoluteString] }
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
        guard let link = response.notification.request.content.userInfo["link"] as? String,
              let url = URL(string: link) else { return }
        _ = await MainActor.run { NSWorkspace.shared.open(url) }
    }
}
