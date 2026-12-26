import Foundation

extension GoogleEvent {
    /// Zoom and Teams invitations often only have the link in the location or description.
    public var joinURL: URL? {
        if let url = videoLink.flatMap(URL.init), url.scheme == "https" { return url }
        return [location, description].lazy.compactMap { $0.flatMap(Self.callURL) }.first
    }

    private static func callURL(in text: String) -> URL? {
        // The description can be HTML.
        text.matches(of: /https:\/\/[^\s"'<>]+/).lazy
            .map { $0.output.replacing("&amp;", with: "&").trimmingCharacters(in: CharacterSet(charactersIn: ".,;)]")) }
            .compactMap(URL.init)
            .first(where: isCall)
    }

    /// These services also have pages that aren't calls, such as dial-in numbers and help.
    private static func isCall(_ url: URL) -> Bool {
        let paths = [
            "zoom.us": ["/j/", "/my/", "/w/", "/s/"], "zoomgov.com": ["/j/", "/my/", "/w/", "/s/"],
            "meet.google.com": ["/"], "teams.microsoft.com": ["/l/meetup-join/", "/meet/"], "teams.live.com": ["/meet/"],
            "webex.com": ["/meet/", "/join/", "/j.php"],
        ]
        guard let host = url.host()?.lowercased(),
              let starts = paths.first(where: { host == $0.key || host.hasSuffix(".\($0.key)") })?.value else { return false }
        return starts.contains { $0 == "/" ? url.path().count > 1 : url.path().contains($0) }
    }
}
