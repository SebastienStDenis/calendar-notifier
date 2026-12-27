import Foundation
import NotifierCore
import os

/// Shows in the Console app.
enum Log {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "calendar-notifier", category: "errors")

    /// Leaves out answers from Google, web addresses and file paths, which can name accounts and calendars.
    static func failure(_ action: String, _ error: any Error) {
        let reason = switch error {
        case let error as HTTPError: "Google error \(error.status)"
        case GitHubError.failed(let reason): "GitHub: \(reason)"
        default: "\((error as NSError).domain) \((error as NSError).code)"
        }
        logger.error("Could not \(action, privacy: .public): \(reason, privacy: .public)")
    }
}
