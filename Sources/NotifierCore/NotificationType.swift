public enum NotificationType: String, CaseIterable, Sendable {
    case added, time, title, location, description, guests, replies, recurrence, cancelled, organizedByMe

    public static let defaults: Set<NotificationType> = [.added, .time, .title, .location, .recurrence, .cancelled]

    public var label: String {
        switch self {
        case .added: return "New events"
        case .time: return "Time changes"
        case .title: return "Title changes"
        case .location: return "Location or video link changes"
        case .description: return "Description changes"
        case .guests: return "Guests added or removed"
        case .replies: return "Guest replies"
        case .recurrence: return "Repeat schedule changes"
        case .cancelled: return "Cancelled events"
        case .organizedByMe: return "New, changed or cancelled events I organize"
        }
    }
}
