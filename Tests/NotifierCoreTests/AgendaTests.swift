import Foundation
import Testing
@testable import NotifierCore

/// Noon where the tests run, because days depend on the time zone.
private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12))!

private func upcoming(
    _ title: String, _ start: Double, _ end: Double, uid: String? = nil, extra: String = ""
) throws -> UpcomingEvent? {
    func text(_ minutes: Double) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(minutes * 60)) }
    let json = """
    {"id":"\(title)","iCalUID":"\(uid ?? title)","summary":"\(title)",
     "start":{"dateTime":"\(text(start))"},"end":{"dateTime":"\(text(end))"}\(extra)}
    """
    let event = try JSONDecoder().decode(GoogleEvent.self, from: Data(json.utf8))
    return UpcomingEvent(event, account: "me@co.com", calendarID: "me@co.com", color: nil, emails: ["me@co.com"])
}

private func agenda(_ events: UpcomingEvent?...) -> Agenda { Agenda(events.compactMap { $0 }, now: now) }

private func joinURL(_ fields: String) throws -> String? {
    try JSONDecoder().decode(GoogleEvent.self, from: Data(#"{"id":"a",\#(fields)}"#.utf8)).joinURL?.absoluteString
}

private func allDay(_ title: String, _ start: String, _ end: String) throws -> UpcomingEvent? {
    let json = #"{"id":"\#(title)","summary":"\#(title)","start":{"date":"\#(start)"},"end":{"date":"\#(end)"}}"#
    let event = try JSONDecoder().decode(GoogleEvent.self, from: Data(json.utf8))
    return UpcomingEvent(event, account: "me@co.com", calendarID: "me@co.com", color: nil, emails: [])
}

@Test func leavesOutEventsYouDoNotAttend() throws {
    #expect(try upcoming("Office", 0, 60, extra: #","eventType":"workingLocation""#) == nil)
    #expect(try upcoming("Gone", 0, 60, extra: #","status":"cancelled""#) == nil)
    #expect(try upcoming("No", 0, 60, extra: #","attendees":[{"email":"me@co.com","responseStatus":"declined"}]"#) == nil)
    #expect(try upcoming("Sync", 0, 60) != nil)
}

@Test func allDayEventsAreSeparate() throws {
    let agenda = try agenda(
        allDay("Holiday", "2026-12-23", "2026-12-24"), allDay("Trip", "2026-12-20", "2026-12-26"),
        allDay("Yesterday", "2026-12-22", "2026-12-23"), allDay("Tomorrow", "2026-12-24", "2026-12-25"),
        upcoming("Out of office", -720, 720))
    #expect(agenda.allDay.map(\.title) == ["Trip", "Holiday", "Out of office"])
    #expect(agenda.events.isEmpty)
    #expect(agenda.menuBarEvent == nil)
}

@Test func tomorrowHasItsOwnAllDayEvents() throws {
    let allDays = try [
        allDay("Today", "2026-12-23", "2026-12-24"), allDay("Both", "2026-12-23", "2026-12-25"),
        allDay("Tomorrow", "2026-12-24", "2026-12-25"), allDay("After", "2026-12-25", "2026-12-26"),
    ].compactMap { $0 }
    let sync = try [upcoming("Sync", 1440, 1470)].compactMap { $0 }
    let later = Agenda(allDays + sync, now: now)
    #expect(later.allDay.map(\.title) == ["Today", "Both"])
    #expect(later.allDayTomorrow.map(\.title) == ["Both", "Tomorrow"])

    let today = Agenda(allDays + sync + [try upcoming("Now", 0, 30)].compactMap { $0 }, now: now)
    #expect(today.allDayTomorrow.isEmpty)
    #expect(Agenda(allDays, now: now).allDayTomorrow.map(\.title) == ["Both", "Tomorrow"])
}

@Test func showsTomorrowOnceTodayIsOver() throws {
    let day = 1440.0
    let tomorrow = try upcoming("Tomorrow", day, day + 30), later = try upcoming("Later", 2 * day, 2 * day + 30)
    let today = try agenda(
        later, upcoming("Over", -60, 0), upcoming("Next", 30, 60), tomorrow, upcoming("Now", -30, 30),
        upcoming("Copy", 30, 60, uid: "Next"))
    #expect(today.events.map(\.title) == ["Now", "Next"])
    #expect(today.isToday)
    #expect(agenda(later, tomorrow).events.map(\.title) == ["Tomorrow"])
    #expect(!agenda(later, tomorrow).isToday)
    #expect(agenda(later).events.isEmpty)
}

@Test func countsEventsThatDoNotFit() throws {
    let events = try (1...7).compactMap { try upcoming("\($0)", Double($0) * 30, Double($0) * 30 + 30) }
    let agenda = Agenda(events, now: now)
    #expect(agenda.events.count == 5)
    #expect(agenda.more.map(\.title) == ["6", "7"])

    let oneMore = Agenda(Array(events.prefix(6)), now: now)
    #expect(oneMore.events.count == 6)
    #expect(oneMore.more.isEmpty)
}

@Test func anEventFromYesterdayIsUnderToday() throws {
    let midnight = Calendar.current.startOfDay(for: now)
    let event = try upcoming("Launch", -780, -660)
    let agenda = Agenda([event].compactMap { $0 }, now: midnight.addingTimeInterval(600))
    #expect(agenda.events.count == 1)
    #expect(agenda.isToday)
}

@Test func menuBarShowsTheEventThatMatters() throws {
    #expect(try agenda(upcoming("Next", 60, 90), upcoming("After", 120, 150)).menuBarEvent?.title == "Next")
    #expect(try agenda(upcoming("Now", -10, 20), upcoming("Next", 20, 40)).menuBarEvent?.title == "Now")
    #expect(try agenda(upcoming("Tomorrow", 1440, 1470)).menuBarEvent == nil)
    #expect(agenda().menuBarEvent == nil)
    // Back to back, the current one stays until it ends. A long one makes room for what starts during it.
    #expect(try agenda(upcoming("Now", -20, 5), upcoming("Next", 5, 40)).menuBarEvent?.title == "Now")
    #expect(try agenda(upcoming("Focus", -120, 120), upcoming("Next", 6, 40)).menuBarEvent?.title == "Focus")
    #expect(try agenda(upcoming("Focus", -120, 120), upcoming("Next", 5, 40)).menuBarEvent?.title == "Next")
    #expect(try agenda(upcoming("Focus", -120, 120), upcoming("Next", -5, 40)).menuBarEvent?.title == "Next")
}

@Test func describesWhenAnEventIs() throws {
    func time(_ minutes: Double) -> String {
        now.addingTimeInterval(minutes * 60).formatted(date: .omitted, time: .shortened)
    }
    #expect(try upcoming("Sync", 12, 42)?.menuBarText(at: now) == "Sync · in 12 m")
    #expect(try upcoming("Sync", 60, 90)?.menuBarText(at: now) == "Sync · \(time(60))")
    #expect(try upcoming("Sync", -30, 60)?.menuBarText(at: now) == "Sync · until \(time(60))")
    #expect(try upcoming("Sync", -30, 18)?.menuBarText(at: now) == "Sync · 18 m left")
    #expect(try upcoming("Sync", 12, 42)?.menuBarText(at: now, showsTitle: false) == "In 12 m")
    #expect(try upcoming("Sync", 60, 90)?.menuBarText(at: now, showsTitle: false) == time(60))
    #expect(try upcoming("Sync", -30, 60)?.menuBarText(at: now, showsTitle: false) == "Until \(time(60))")
    #expect(try upcoming("Sync", -30, 18)?.menuBarText(at: now, showsTitle: false) == "18 m left")
    // Cards always have the full range, with the time left during the event, or a note within an hour of the start.
    func note(_ start: Double, _ end: Double) throws -> String? {
        let parts = try upcoming("Sync", start, end)!.detail(at: now).components(separatedBy: " · ")
        #expect(parts[0].contains("–"))
        return parts.count > 1 ? parts[1] : nil
    }
    #expect(try note(-30, 18) == "18 m left")
    #expect(try note(-30, 60) == "1 h left")
    #expect(try note(-30, 80) == "1 h 20 m left")
    #expect(try note(12, 42) == "in 12 m")
    #expect(try note(60, 90) == nil)
    #expect(try upcoming("Quarterly planning with the whole team", 60, 90)?.menuBarText(at: now)
        == "Quarterly plannin… \(time(60))")
}

@Test func findsTheVideoCall() throws {
    #expect(try joinURL(#""hangoutLink":"https://meet.google.com/abc""#) == "https://meet.google.com/abc")
    #expect(try joinURL(#""hangoutLink":"file:///Applications""#) == nil)
    #expect(try joinURL(#""location":"Room 4, https://us02web.zoom.us/j/123?pwd=x""#) == "https://us02web.zoom.us/j/123?pwd=x")
    #expect(try joinURL(#""description":"<a href=\"https://co.webex.com/co/j.php?a=1&amp;b=2\">Join</a>""#)
        == "https://co.webex.com/co/j.php?a=1&b=2")
    #expect(try joinURL(#""description":"See https://zoom.us/u/abc then https://teams.microsoft.com/l/meetup-join/19.""#)
        == "https://teams.microsoft.com/l/meetup-join/19")
    #expect(try joinURL(#""location":"https://zoom.us.example.com/j/1""#) == nil)
    #expect(try joinURL(#""description":"https://support.zoom.us/hc/en-us""#) == nil)
}

@Test func asksForSeparateRepeats() async throws {
    let sync = CalendarSync { request in
        let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(query.contains(URLQueryItem(name: "singleEvents", value: "true")))
        #expect(!query.contains { $0.name == "eventTypes" })
        return (Data(#"{"items":[{"id":"a"}]}"#.utf8), 200)
    }
    #expect(try await sync.upcoming(in: "me@co.com", accessToken: "t", now: now).map(\.id) == ["a"])
}
