public enum NotificationType: String, CaseIterable, Sendable {
    case added, changed, cancelled, replies

    public var label: String {
        switch self {
        case .added: "New events"
        case .changed: "Changes"
        case .cancelled: "Cancelled"
        case .replies: "Replies"
        }
    }
}
