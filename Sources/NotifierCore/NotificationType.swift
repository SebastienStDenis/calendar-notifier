public enum NotificationType: String, CaseIterable, Sendable {
    case added, changed, cancelled, replies

    public var label: String {
        switch self {
        case .added: "Invitations"
        case .changed: "Updates"
        case .cancelled: "Cancellations"
        case .replies: "Replies"
        }
    }
}
