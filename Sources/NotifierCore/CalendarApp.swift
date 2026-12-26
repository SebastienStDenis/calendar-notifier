/// Where an event opens when its notification is clicked.
public enum CalendarApp: String, CaseIterable, Sendable {
    case google, notion, apple

    public var label: String {
        switch self {
        case .google: "Google Calendar"
        case .notion: "Notion Calendar"
        case .apple: "macOS Calendar"
        }
    }
}
