import Foundation
import Testing
@testable import NotifierCore

private let now = ISO8601DateFormatter().date(from: "2026-12-23T12:00:00Z")!

private func event(_ json: String) throws -> GoogleEvent {
    try JSONDecoder().decode(GoogleEvent.self, from: Data(json.utf8))
}

private func meeting(
    id: String = "a", title: String = "Sync", start: String = "2026-12-24T15:00:00Z",
    end: String = "2026-12-24T15:30:00Z", extra: String = ""
) throws -> GoogleEvent {
    try event("""
    {"id":"\(id)","status":"confirmed","summary":"\(title)","iCalUID":"\(id)@google.com",
     "start":{"dateTime":"\(start)"},"end":{"dateTime":"\(end)"}\(extra)}
    """)
}

private func series(id: String = "s", title: String = "Weekly", rule: String = "RRULE:FREQ=WEEKLY") throws -> GoogleEvent {
    try meeting(id: id, title: title, start: "2026-01-01T15:00:00Z", end: "2026-01-01T15:30:00Z",
                extra: #","recurrence":["\#(rule)"]"#)
}

private func detect(
    _ items: [GoogleEvent], since old: [GoogleEvent] = [], lastSync: Date? = nil,
    enabled: Set<NotificationType> = Set(NotificationType.allCases)
) -> [Change] {
    ChangeDetector.changes(
        in: items, since: Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0) }), lastSync: lastSync,
        emails: ["me@co.com", "me@home.com"], enabled: enabled, now: now)
}

@Test func reportsAddedMovedAndCancelled() throws {
    let original = try meeting()
    #expect(detect([original]).map(\.kind) == [.added])

    let moved = try meeting(start: "2026-12-24T15:15:00Z", end: "2026-12-24T15:45:00Z")
    #expect(detect([moved], since: [original]).map(\.kind) == [.updated([.time])])

    let cancelled = detect([try event(#"{"id":"a","status":"cancelled"}"#)], since: [original])
    #expect(cancelled == [Change(kind: .cancelled, event: original)])
}

@Test func ignoresNoise() throws {
    let original = try meeting()
    let sameInstant = try meeting(start: "2026-12-24T10:00:00-05:00", end: "2026-12-24T10:30:00-05:00",
                                  extra: #","attendees":[{"email":"x@y.z","responseStatus":"accepted"}]"#)
    #expect(detect([sameInstant], since: [original]).isEmpty)
    #expect(detect([try event(#"{"id":"unknown","status":"cancelled"}"#)]).isEmpty)
    #expect(detect([try meeting(start: "2026-12-01T10:00:00Z", end: "2026-12-01T11:00:00Z")]).isEmpty)
}

@Test func singleOccurrenceIsComparedWithItsSeries() throws {
    let extra = #","recurringEventId":"s","originalStartTime":{"dateTime":"2026-12-24T15:00:00Z"}"#
    let weekly = try series()
    #expect(detect([try meeting(id: "s_1", title: "Weekly", extra: extra)], since: [weekly]).isEmpty)

    let cancelled = detect([try event(#"{"id":"s_1","status":"cancelled"\#(extra)}"#)], since: [weekly])
    #expect(cancelled.map(\.kind) == [.cancelled])
    #expect(cancelled.first?.event.start == .timed(ISO8601DateFormatter().date(from: "2026-12-24T15:00:00Z")!))
    #expect(cancelled.first?.event.title == "Weekly")
}

@Test func seriesChangeIsReportedOnce() throws {
    let extra = #","recurringEventId":"s","originalStartTime":{"dateTime":"2026-12-24T15:00:00Z"}"#
    let old = [try series(), try meeting(id: "s_1", title: "Weekly", extra: extra)]
    let changes = detect([try series(title: "Renamed"), try meeting(id: "s_1", title: "Renamed", extra: extra)], since: old)
    #expect(changes.map(\.event.id) == ["s"])
}

@Test func thisAndFollowingEditIsOneUpdate() throws {
    let truncated = try series(rule: "RRULE:FREQ=WEEKLY;UNTIL=20261224T045959Z")
    let split = try meeting(id: "s_R20261224T150000", title: "Renamed", extra: #","recurrence":["RRULE:FREQ=WEEKLY"]"#)
    let changes = detect([truncated, split], since: [try series()])
    #expect(changes.map(\.kind) == [.updated([.title])])
}

private let editedOccurrence = #","recurringEventId":"s","originalStartTime":{"dateTime":"2026-12-24T15:00:00Z"}"#
private let shortened = "RRULE:FREQ=WEEKLY;UNTIL=20261224T045959Z"

private func split(
    id: String = "s_R20261224T150000", title: String = "Weekly", rule: String = "RRULE:FREQ=WEEKLY", extra: String = ""
) throws -> GoogleEvent {
    try meeting(id: id, title: title, extra: #","recurrence":["\#(rule)"]\#(extra)"#)
}

@Test func splitHidesOccurrencesGoogleReplaces() throws {
    let cancelled = try event(#"{"id":"s_1","status":"cancelled"\#(editedOccurrence)}"#)
    let renamed = detect([try series(rule: shortened), try split(title: "Renamed"), cancelled], since: [try series()])
    #expect(renamed.map(\.event.title) == ["Renamed"])

    let inNewSeries = try meeting(id: "n_1", title: "Weekly", extra: #","recurringEventId":"s_R20261224T150000""#)
    let recolored = try split(extra: #","colorId":"5""#)
    #expect(detect([try series(rule: shortened), recolored, inNewSeries], since: [try series()]).isEmpty)
}

@Test func movingASeriesHidesItsOccurrencesEvenWhenTimeChangesAreOff() throws {
    let moved = try meeting(id: "s", title: "Weekly", start: "2026-01-01T17:00:00Z", end: "2026-01-01T17:30:00Z",
                            extra: #","recurrence":["RRULE:FREQ=WEEKLY"]"#)
    let cancelled = try event(#"{"id":"s_1","status":"cancelled"\#(editedOccurrence)}"#)
    #expect(detect([moved, cancelled], since: [try series()], enabled: [.cancelled]).isEmpty)
}

@Test func cancelledOccurrenceIsReportedWhenTheSeriesOnlyChangedItsText() throws {
    let described = try meeting(id: "s", title: "Weekly", start: "2026-01-01T15:00:00Z", end: "2026-01-01T15:30:00Z",
                                extra: #","description":"Hi","recurrence":["RRULE:FREQ=WEEKLY"]"#)
    let cancelled = try event(#"{"id":"s_1","status":"cancelled"\#(editedOccurrence)}"#)
    #expect(detect([described, cancelled], since: [try series()]).map(\.kind) == [.updated([.details]), .cancelled])
}

@Test func splitReportsRepeatChangesButNotADifferentFirstWeekday() throws {
    let everyTwoWeeks = try split(rule: "RRULE:FREQ=WEEKLY;INTERVAL=2")
    #expect(detect([try series(rule: shortened), everyTwoWeeks], since: [try series()]).map(\.kind) == [.updated([.recurrence])])

    let daily = try meeting(id: "s", title: "Daily", start: "2026-12-21T15:00:00Z", end: "2026-12-21T15:30:00Z",
                            extra: #","recurrence":["RRULE:FREQ=DAILY"]"#)
    #expect(detect([try split(title: "Daily", rule: "RRULE:FREQ=DAILY")], since: [daily]).isEmpty)
}

@Test func splitKeepsItsTimeAcrossClockChanges() throws {
    func inNewYork(_ id: String, _ start: String, _ end: String) throws -> GoogleEvent {
        try event("""
        {"id":"\(id)","summary":"Weekly","recurrence":["RRULE:FREQ=WEEKLY"],
         "start":{"dateTime":"\(start)","timeZone":"America/New_York"},
         "end":{"dateTime":"\(end)","timeZone":"America/New_York"}}
        """)
    }
    let summer = try inNewYork("s", "2026-07-02T14:00:00Z", "2026-07-02T14:30:00Z")
    let winter = try inNewYork("s_R20261224T150000", "2026-12-24T15:00:00Z", "2026-12-24T15:30:00Z")
    #expect(detect([winter], since: [summer]).isEmpty)
}

@Test func secondSplitIsComparedWithTheFirst() throws {
    let first = try split(id: "s_R20261210T150000", title: "B")
    #expect(detect([try split(title: "B")], since: [try series(title: "A", rule: shortened), first]).isEmpty)
}

@Test func splitsMadeAndDeletedBetweenChecks() throws {
    let cancelled = try ["s", "s_R20261224T150000", "s_R20261231T150000"].map {
        try event(#"{"id":"\#($0)","status":"cancelled"}"#)
    }
    #expect(detect(cancelled, since: [try series()]).map(\.event.id) == ["s"])
    #expect(detect([try series(), cancelled[1]], since: [try series()]).isEmpty)
}

@Test func unknownFinishedSplitIsIgnored() throws {
    let finished = try meeting(id: "s_R20260301T150000", start: "2026-03-01T15:00:00Z", end: "2026-03-01T15:30:00Z",
                               extra: #","recurrence":["RRULE:FREQ=WEEKLY;UNTIL=20260601T000000Z"]"#)
    let changes = detect([finished, try series(title: "Renamed")], since: [try series()])
    #expect(changes.map(\.kind) == [.updated([.title])])
}

@Test func splitIsNotComparedWithALaterOne() throws {
    let later = try meeting(id: "s_R20270304T150000", title: "C", start: "2027-03-04T15:00:00Z", end: "2027-03-04T15:30:00Z",
                            extra: #","recurrence":["RRULE:FREQ=WEEKLY"]"#)
    let original = try series(title: "A", rule: "RRULE:FREQ=WEEKLY;UNTIL=20270303T045959Z")
    #expect(detect([try series(title: "A", rule: shortened), try split(title: "A")], since: [original, later]).isEmpty)
}

@Test func monthlySplitReportsANewDay() throws {
    let monthly = try meeting(id: "s", start: "2026-01-15T15:00:00Z", end: "2026-01-15T15:30:00Z",
                              extra: #","recurrence":["RRULE:FREQ=MONTHLY"]"#)
    let moved = try meeting(id: "s_R20270115T150000", start: "2027-01-18T15:00:00Z", end: "2027-01-18T15:30:00Z",
                            extra: #","recurrence":["RRULE:FREQ=MONTHLY"]"#)
    #expect(detect([moved], since: [monthly]).map(\.kind) == [.updated([.date])])
}

@Test func organizerIsShownTheSameOnEveryCalendar() throws {
    func copy(isOwnCalendar: Bool) throws -> NotificationText {
        let event = try meeting(extra: #","organizer":{"email":"ann@co.com","self":\#(isOwnCalendar)}"#)
        return NotificationText(change: Change(kind: .added, event: event), emails: ["me@co.com"])
    }
    #expect(try copy(isOwnCalendar: true) == copy(isOwnCalendar: false))
}

@Test func invitesFromMyOtherAccountAreMine() throws {
    #expect(detect([try meeting(extra: #","organizer":{"email":"me@home.com"}"#)]).isEmpty)
}

@Test func cancelledOccurrenceBeforeASplitIsReported() throws {
    let march = "RRULE:FREQ=WEEKLY;UNTIL=20270304T045959Z"
    let later = try meeting(id: "s_R20270304T150000", title: "Renamed", start: "2027-03-04T15:00:00Z",
                            end: "2027-03-04T15:30:00Z", extra: #","recurrence":["RRULE:FREQ=WEEKLY"]"#)
    let cancelled = try event(#"{"id":"s_1","status":"cancelled"\#(editedOccurrence)}"#)
    #expect(detect([try series(rule: march), later, cancelled], since: [try series()]).map(\.event.id)
        == ["s_1", "s_R20270304T150000"])
    #expect(Set(detect([try series(rule: march), cancelled], since: [try series()]).map(\.event.id)) == ["s", "s_1"])
}

@Test func undoingASavedSplitIsNotACancellation() throws {
    let undone = try event(#"{"id":"s_R20261224T150000","status":"cancelled"}"#)
    let changes = detect([try series(), undone], since: [try series(rule: shortened), try split()])
    #expect(!changes.contains { $0.kind == .cancelled })
    #expect(detect([undone], since: [try series(rule: shortened), try split()]).map(\.kind) == [.cancelled])
}

@Test func undoingASecondSplitIsNotACancellation() throws {
    let second = "s_R20261224T150000"
    let first = "s_R20261210T150000"
    let saved = [try series(rule: "RRULE:FREQ=WEEKLY;UNTIL=20261210T045959Z"), try series(id: first, rule: shortened), try split()]
    let undone = try event(#"{"id":"\#(second)","status":"cancelled"}"#)
    #expect(!detect([try series(id: first), undone], since: saved).contains { $0.kind == .cancelled })
    let bothUndone = [try series(), try event(#"{"id":"\#(first)","status":"cancelled"}"#), undone]
    #expect(!detect(bothUndone, since: saved).contains { $0.kind == .cancelled })
}

@Test func undoingASplitDoesNotReportRestoredOccurrencesAsNew() throws {
    let saved = [try series(rule: shortened), try split(), try event(#"{"id":"s_1","status":"cancelled"\#(editedOccurrence)}"#)]
    let restored = [try series(), try event(#"{"id":"s_R20261224T150000","status":"cancelled"}"#),
                    try meeting(id: "s_1", title: "Weekly", extra: editedOccurrence)]
    #expect(!detect(restored, since: saved).contains { $0.kind == .added })
}

@Test func allDaySplitHidesOccurrencesGoogleReplaces() throws {
    func allDay(_ id: String, _ title: String, _ start: String, _ end: String, _ rule: String) throws -> GoogleEvent {
        try event("""
        {"id":"\(id)","summary":"\(title)","start":{"date":"\(start)"},"end":{"date":"\(end)"},"recurrence":["RRULE:FREQ=WEEKLY\(rule)"]}
        """)
    }
    let cancelled = try event("""
    {"id":"s_1","status":"cancelled","recurringEventId":"s","originalStartTime":{"date":"2026-12-24"}}
    """)
    let changes = detect([
        try allDay("s", "Weekly", "2026-01-01", "2026-01-02", ";UNTIL=20261223"),
        try allDay("s_R20261224", "Renamed", "2026-12-24", "2026-12-25", ""), cancelled,
    ], since: [try allDay("s", "Weekly", "2026-01-01", "2026-01-02", "")])
    #expect(changes.map(\.event.id) == ["s_R20261224"])
}

@Test func splitDayIsComparedOnlyWhenBothRulesUseTheStartDate() throws {
    func yearly(_ id: String, _ day: String) throws -> GoogleEvent {
        try meeting(id: id, start: "\(day)T15:00:00Z", end: "\(day)T15:30:00Z", extra: #","recurrence":["RRULE:FREQ=YEARLY"]"#)
    }
    #expect(detect([try yearly("s_R20270115T150000", "2027-01-18")], since: [try yearly("s", "2026-01-15")]).count == 1)
    #expect(detect([try split(rule: "RRULE:FREQ=MONTHLY")], since: [try series()]).map(\.kind) == [.updated([.recurrence])])
}

@Test func splitMovedPastALaterSplitKeepsItsOwnHistory() throws {
    let later = try meeting(id: "s_R20270107T150000", title: "C", start: "2027-01-07T15:00:00Z", end: "2027-01-07T15:30:00Z",
                            extra: #","recurrence":["RRULE:FREQ=WEEKLY"]"#)
    let moved = try meeting(id: "s_R20261231T150000", title: "Weekly", start: "2027-01-08T15:00:00Z", end: "2027-01-08T15:30:00Z",
                            extra: #","recurrence":["RRULE:FREQ=WEEKLY"]"#)
    #expect(detect([moved], since: [try series(), later]).isEmpty)
}

@Test func seriesWithoutANextDateDoesNotShowAnOldOne() throws {
    #expect(NotificationText(change: Change(kind: .added, event: try series()), emails: []).body == "Repeating event")
}

@Test func expiredTokenReportsEventsThatDisappeared() async throws {
    let google = FakeGoogle([("{}", 410), (#"{"items":[],"nextSyncToken":"t2"}"#, 200)])
    var state = SavedCalendar(CalendarInfo(id: "team#1@co.com", primary: true))
    state.syncToken = "t1"
    let finished = try series(id: "c", rule: "RRULE:FREQ=WEEKLY;COUNT=3")
    state.events = ["a": try meeting(), "c": finished]
    let changes = try await CalendarSync { await google.respond(to: $0) }
        .run(&state, emails: ["me@co.com", "me@home.com"], enabled: Set(NotificationType.allCases), accessToken: "x", now: now)
    #expect(changes.map(\.event.id) == ["a"] && changes.map(\.kind) == [.cancelled])
}

@Test func calendarChoicesSurviveAListUpdate() throws {
    var account = AccountState(email: "me@co.com")
    account.update(with: [CalendarInfo(id: "team", summary: "Team"), CalendarInfo(id: "me", summary: "Me", primary: true)])
    #expect(account.calendars.map(\.id) == ["me", "team"] && account.calendars.map(\.isOn) == [true, false])

    account.calendars[0].syncToken = "t1"
    account.calendars[0].lastSync = now
    account.calendars[1].toggle()
    account.update(with: [CalendarInfo(id: "me", summary: "Me", primary: true), CalendarInfo(id: "team", summary: "Product")])
    #expect(account.calendars.map(\.isOn) == [true, true] && account.calendars[0].syncToken == "t1")
    #expect(account.calendars[0].lastSync == now && account.calendars[1].name == "Product")

    account.calendars[0].toggle()
    #expect(account.calendars[0].syncToken == nil && account.calendars[0].lastSync == nil)
}

@Test func sharedCalendarEventsAreMineOnlyIfICreatedThem() throws {
    func created(by email: String) throws -> GoogleEvent {
        try meeting(extra: #","organizer":{"email":"team@group.calendar.google.com","self":true},"creator":{"email":"\#(email)"}"#)
    }
    #expect(detect([try created(by: "ann@co.com")]).map(\.kind) == [.added])
    #expect(detect([try created(by: "me@co.com")]).isEmpty)
}

@Test func signInWithoutCalendarAccessFails() async throws {
    let auth = GoogleAuth(clientID: "i") { _ in
        (Data(#"{"access_token":"a","expires_in":3600,"refresh_token":"r","scope":"openid email"}"#.utf8), 200)
    }
    await #expect(throws: AuthError.calendarNotAllowed) { try await auth.exchange(code: "c", for: SignInRequest(clientID: "i")) }
}

@Test func endingASeriesCountsAsCancelled() throws {
    let ended = try series(rule: "RRULE:FREQ=WEEKLY;UNTIL=20261222T045959Z")
    #expect(detect([ended], since: [try series()]).map(\.kind) == [.cancelled])
}

@Test func reportsOnlyEnabledTypes() throws {
    let old = try meeting()
    let new = try meeting(title: "Planning")
    let cancelled = try event(#"{"id":"a","status":"cancelled"}"#)
    #expect(detect([new], since: [old], enabled: [.changed]).map(\.kind) == [.updated([.title])])
    #expect(detect([new], since: [old], enabled: [.added, .cancelled, .replies]).isEmpty)
    #expect(detect([new], enabled: [.changed, .cancelled, .replies]).isEmpty)
    #expect(detect([cancelled], since: [old], enabled: [.added, .changed, .replies]).isEmpty)
}

@Test func onlyRepliesAreReportedForMyOwnEvents() throws {
    func planned(by organizer: String, title: String = "Sync", reply: String) throws -> GoogleEvent {
        try meeting(title: title, extra: """
        ,"organizer":{"email":"\(organizer)"},"attendees":[{"email":"ann@co.com","responseStatus":"\(reply)"}]
        """)
    }
    let old = try planned(by: "me@co.com", reply: "needsAction")
    let new = try planned(by: "me@co.com", title: "Planning", reply: "declined")
    #expect(detect([new]).isEmpty)
    #expect(detect([try event(#"{"id":"a","status":"cancelled"}"#)], since: [old]).isEmpty)
    #expect(detect([new], since: [old], enabled: [.added, .changed, .cancelled]).isEmpty)

    let reply = detect([new], since: [old])
    #expect(reply.map(\.kind) == [.updated([.reply(Change.Reply(name: "ann@co.com", status: "declined"))])])
    let text = NotificationText(change: reply[0], emails: [])
    #expect(text.title == "Planning" && text.subtitle == "ann@co.com declined")

    let theirs = [try planned(by: "bob@co.com", reply: "needsAction"), try planned(by: "bob@co.com", reply: "accepted")]
    #expect(detect([theirs[1]], since: [theirs[0]]).isEmpty)
}

@Test func declinedEventsAreIgnored() throws {
    func invite(_ title: String, reply: String, start: String = "2026-12-24T15:00:00Z") throws -> GoogleEvent {
        try meeting(id: title, title: title, start: start, extra: #","attendees":[{"email":"me@co.com","responseStatus":"\#(reply)"}]"#)
    }
    let declined = try invite("a", reply: "declined")
    var moved = declined
    moved.location = "Room 2"
    #expect(detect([declined]).isEmpty)
    #expect(detect([moved], since: [declined]).isEmpty)
    #expect(detect([try event(#"{"id":"a","status":"cancelled"}"#)], since: [declined]).isEmpty)

    let removedByMe = try event("""
    {"id":"a","status":"cancelled","attendees":[{"email":"me@co.com","responseStatus":"declined"}]}
    """)
    #expect(detect([removedByMe], since: [try invite("a", reply: "accepted")]).isEmpty)

    let accepted = try invite("b", reply: "accepted", start: "2026-12-25T15:00:00Z")
    var calendar = SavedCalendar(try JSONDecoder().decode(CalendarInfo.self, from: Data(#"{"id":"me@co.com"}"#.utf8)))
    calendar.events = ["a": declined, "b": accepted]
    #expect(calendar.nextEvent(after: now, emails: ["me@co.com"])?.id == "b")
}

@Test func changesToMyEventsAreReportedWhenGuestsCanEdit() throws {
    func mine(_ title: String, guests: String) throws -> GoogleEvent {
        try meeting(title: title, extra: #","organizer":{"email":"me@co.com"},"guestsCanModify":true,"attendees":[\#(guests)]"#)
    }
    let ann = #"{"email":"ann@co.com"}"#
    #expect(detect([try mine("New", guests: ann)], since: [try mine("Old", guests: ann)]).map(\.kind) == [.updated([.title])])
    #expect(detect([try mine("New", guests: "")], since: [try mine("Old", guests: "")]).isEmpty)
    #expect(detect([try mine("New", guests: ann)]).isEmpty)
}

@Test func eachReplyIsItsOwnNotification() throws {
    func mine(at minute: Int, ann: String, bo: String) throws -> GoogleEvent {
        try meeting(start: "2026-12-24T15:\(minute):00Z", end: "2026-12-24T16:\(minute):00Z", extra: """
        ,"organizer":{"email":"me@co.com"},"guestsCanModify":true,"attendees":[
        {"email":"ann@co.com","displayName":"Ann","responseStatus":"\(ann)"},
        {"email":"bo@co.com","displayName":"Bo","responseStatus":"\(bo)"}]
        """)
    }
    let changes = detect([try mine(at: 15, ann: "accepted", bo: "tentative")],
                         since: [try mine(at: 10, ann: "needsAction", bo: "needsAction")])
    #expect(changes.map { NotificationText(change: $0, emails: ["me@co.com"]).subtitle }
        == ["Time changed", "Ann accepted", "Bo tentatively accepted"])
}

@Test func dateAndTimeAreToldApart() throws {
    func at(_ start: String, _ end: String) throws -> GoogleEvent { try meeting(start: start, end: end) }
    let original = try at("2026-12-24T15:00:00Z", "2026-12-24T15:30:00Z")
    let nextDay = try at("2026-12-25T15:00:00Z", "2026-12-25T15:30:00Z")
    let nextDayLater = try at("2026-12-25T16:00:00Z", "2026-12-25T16:30:00Z")
    let longer = try at("2026-12-24T15:00:00Z", "2026-12-24T16:00:00Z")
    #expect(detect([nextDay], since: [original]).map(\.kind) == [.updated([.date])])
    #expect(detect([nextDayLater], since: [original]).map(\.kind) == [.updated([.date, .time])])
    #expect(detect([longer], since: [original]).map(\.kind) == [.updated([.time])])

    let friday = try meeting(id: "s", title: "Weekly", start: "2026-01-02T15:00:00Z", end: "2026-01-02T15:30:00Z",
                             extra: #","recurrence":["RRULE:FREQ=WEEKLY"]"#)
    #expect(detect([friday], since: [try series()]).map(\.kind) == [.updated([.date])])
    let fridayLater = try meeting(id: "s", title: "Weekly", start: "2026-01-02T16:00:00Z", end: "2026-01-02T16:30:00Z",
                                  extra: #","recurrence":["RRULE:FREQ=WEEKLY"]"#)
    #expect(detect([fridayLater], since: [try series()]).map(\.kind) == [.updated([.date, .time])])
}

@Test func movingToAnotherTimeZoneChangesTheTime() throws {
    func nine(_ start: String, _ end: String, _ zone: String) throws -> GoogleEvent {
        try event("""
        {"id":"a","start":{"dateTime":"\(start)","timeZone":"\(zone)"},"end":{"dateTime":"\(end)","timeZone":"\(zone)"}}
        """)
    }
    let newYork = try nine("2026-12-28T14:00:00Z", "2026-12-28T14:15:00Z", "America/New_York")
    let chicago = try nine("2026-12-28T15:00:00Z", "2026-12-28T15:15:00Z", "America/Chicago")
    let kind = try #require(detect([chicago], since: [newYork]).first?.kind)
    guard case .updated(let differences) = kind else { Issue.record("Not an update"); return }
    #expect(differences.contains(.time))
}

@Test func allDayLengthIgnoresClockChanges() throws {
    func allDay(_ start: String, _ end: String) throws -> GoogleEvent {
        try event(#"{"id":"a","start":{"date":"\#(start)"},"end":{"date":"\#(end)"}}"#)
    }
    #expect(try allDay("2027-03-14", "2027-03-15").duration == allDay("2027-03-21", "2027-03-22").duration)
}

@Test func describesWhatHappened() throws {
    func text(_ kind: Change.Kind, _ event: GoogleEvent) -> String {
        NotificationText(change: Change(kind: kind, event: event), emails: ["me@co.com"]).subtitle
    }
    let ann = #","organizer":{"email":"ann@co.com","displayName":"Ann"}"#
    let invitation = try meeting(extra: ann + #","location":"Room 4","attendees":[{"email":"me@co.com"}]"#)
    #expect(text(.added, invitation) == "Invitation from Ann")
    #expect(text(.added, try meeting(extra: ann)) == "New event")
    #expect(text(.cancelled, invitation) == "Canceled")
    #expect(text(.updated([.date]), invitation) == "Date changed")
    #expect(text(.updated([.time, .location, .details]), invitation) == "Time and location changed")
    #expect(text(.updated([.date, .time, .location]), invitation) == "Date, time, and location changed")
    #expect(text(.updated([.location]), invitation) == "Location changed to Room 4")
    #expect(text(.updated([.location]), try meeting(extra: #","location":"Room 5, https://zoom.example/1""#)) == "Location changed")
    #expect(text(.updated([.location]), try meeting()) == "Location removed")
    #expect(text(.updated([.title]), invitation) == "Title changed")
    #expect(text(.updated([.title, .recurrence, .details]), invitation) == "Title changed")
    #expect(text(.updated([.time, .title]), invitation) == "Time changed")
    #expect(text(.updated([.location, .title]), invitation) == "Location changed to Room 4")
    #expect(text(.updated([.recurrence, .details]), invitation) == "Repeat frequency or end date changed")
    #expect(text(.updated([.videoLink]), invitation) == "Video call updated")
    #expect(text(.updated([.details]), invitation) == "Details changed")
}

@Test func buildsNotionLink() throws {
    let event = try meeting()
    let id = UUID()
    let link = NotionCalendarLink(event: event, id: id)
    #expect(link?.url.absoluteString
        == "cron://event/a%40google.com?id=\(id.uuidString)&startTime=2026-12-24T15%3A00%3A00.000Z&type=uid")
    #expect(link?.urlWhenHidden.absoluteString
        == "cron://showEvent?iCalUID=a%40google.com&startDate=2026-12-24T15%3A00%3A00.000Z")
    #expect(NotionCalendarLink(event: event)?.url != NotionCalendarLink(event: event)?.url)
}

@Test func buildsGoogleCalendarURL() throws {
    let link = #","htmlLink":"https://www.google.com/calendar/event?eid=abc""#
    #expect(try meeting(extra: link).googleCalendarURL(account: "me@co.com", calendarID: "me@co.com")?.absoluteString
        == "https://www.google.com/calendar/event?eid=abc&authuser=me%40co.com")
    let allDay = try event(#"{"id":"a","start":{"date":"2026-12-24"},"end":{"date":"2026-12-25"}}"#)
    #expect(allDay.googleCalendarDayURL(account: "me@co.com")?.absoluteString
        == "https://calendar.google.com/calendar/r/day/2026/12/24?authuser=me%40co.com")
}

@Test func buildsGoogleCalendarURLForEventsSavedWithoutALink() throws {
    func eventAndCalendar(_ calendarID: String) throws -> String? {
        let url = try #require(try meeting().googleCalendarURL(account: "me@co.com", calendarID: calendarID))
        #expect(url.absoluteString.hasPrefix("https://www.google.com/calendar/event?eid="))
        #expect(url.absoluteString.hasSuffix("&authuser=me%40co.com"))
        var eid = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value)
        #expect(!eid.contains("="))
        eid += String(repeating: "=", count: (4 - eid.count % 4) % 4)
        return Data(base64Encoded: eid).map { String(decoding: $0, as: UTF8.self) }
    }
    #expect(try eventAndCalendar("me@co.com") == "a me@co.com")
    #expect(try eventAndCalendar("me@gmail.com") == "a me@m")
    #expect(try eventAndCalendar("team@group.calendar.google.com") == "a team@g")
}

@Test func repliesFromGuestsInvitedSinceTheLastCheckAreReported() throws {
    func mine(_ guests: [String: String], created: String = "2026-12-23T11:00:00.000Z", extra: String = "") throws -> GoogleEvent {
        let attendees = guests.map { #"{"email":"\#($0)@co.com","responseStatus":"\#($1)"}"# }.joined(separator: ",")
        return try meeting(extra: #","created":"\#(created)","organizer":{"email":"me@co.com"},"attendees":[\#(attendees)]\#(extra)"#)
    }
    func subtitles(_ changes: [Change]) -> [String] {
        changes.map { NotificationText(change: $0, emails: ["me@co.com"]).subtitle }
    }
    let lastSync = now - 7200
    let replied = try mine(["me": "accepted", "ann": "accepted", "bo": "needsAction", "cy": "declined"])
    let expected = ["ann@co.com accepted", "cy@co.com declined"]
    #expect(subtitles(detect([replied], since: [try mine(["bo": "needsAction"])])) == expected)
    #expect(subtitles(detect([replied], lastSync: lastSync)) == expected)
    #expect(subtitles(detect([try mine(["ann": "accepted"], extra: #","recurrence":["RRULE:FREQ=WEEKLY"]"#)], lastSync: lastSync))
        == ["ann@co.com accepted"])

    var occurrence = try mine(["ann": "declined"], extra: #","recurringEventId":"a""#)
    occurrence.id = "a_1"
    for (reply, expected) in [("needsAction", ["ann@co.com declined"]), ("accepted", ["ann@co.com accepted", "ann@co.com declined"]),
                              ("declined", ["ann@co.com declined"])] {
        let weekly = try mine(["ann": reply], extra: #","recurrence":["RRULE:FREQ=WEEKLY"]"#)
        #expect(subtitles(detect([weekly, occurrence], lastSync: lastSync)).sorted() == expected)
    }

    #expect(detect([try mine(["ann": "needsAction"])], lastSync: lastSync).isEmpty)
    #expect(detect([try mine(["ann": "accepted"], created: "2026-12-01T11:00:00.000Z")], lastSync: lastSync).isEmpty)
    #expect(detect([replied], lastSync: lastSync, enabled: [.added, .changed, .cancelled]).isEmpty)
}

@Test func allDayRangeExcludesGoogleEndDate() throws {
    let day = NotificationText.timeRange(from: .allDay("2026-12-24"), to: .allDay("2026-12-25"))
    #expect(day.contains("24") && !day.contains("25"))
}

private actor FakeGoogle {
    var responses: [(String, Int)]
    var requests: [URLRequest] = []
    init(_ responses: [(String, Int)]) { self.responses = responses }
    func respond(to request: URLRequest) -> (Data, Int) {
        requests.append(request)
        let (body, status) = responses.removeFirst()
        return (Data(body.utf8), status)
    }
}

@Test func syncTakesBaselineThenPagesThenRecoversFromExpiredToken() async throws {
    func item(_ id: String, _ title: String) -> String {
        """
        {"id":"\(id)","summary":"\(title)","start":{"date":"2026-12-30"},"end":{"date":"2026-12-31"}}
        """
    }
    let google = FakeGoogle([
        (#"{"items":[\#(item("a", "One"))],"nextSyncToken":"t1"}"#, 200),
        (#"{"items":[\#(item("a", "Two"))],"nextPageToken":"p2"}"#, 200),
        (#"{"items":[\#(item("b", "New"))],"nextSyncToken":"t2"}"#, 200),
        ("{}", 410),
        (#"{"items":[\#(item("a", "Two")),\#(item("b", "Newer"))],"nextSyncToken":"t3"}"#, 200),
    ])
    let sync = CalendarSync { await google.respond(to: $0) }
    var state = SavedCalendar(CalendarInfo(id: "team#1@co.com", primary: true))

    #expect(try await sync.run(&state, emails: ["me@co.com", "me@home.com"], enabled: Set(NotificationType.allCases), accessToken: "x", now: now).isEmpty)
    #expect(Set(try await sync.run(&state, emails: ["me@co.com", "me@home.com"], enabled: Set(NotificationType.allCases), accessToken: "x", now: now).map(\.event.title)) == ["Two", "New"])
    #expect(try await sync.run(&state, emails: ["me@co.com", "me@home.com"], enabled: Set(NotificationType.allCases), accessToken: "x", now: now).map(\.event.title) == ["Newer"])
    #expect(state.syncToken == "t3" && state.lastSync == now)

    let queries = await google.requests.map { $0.url!.query! }
    #expect(await google.requests[0].url!.absoluteString.contains("/calendars/team%231%40co.com/events?"))
    #expect(queries[0].contains("timeMin=") && !queries[0].contains("syncToken"))
    #expect(queries[2].contains("pageToken=p2") && queries[2].contains("syncToken=t1"))
    #expect(!queries[2].contains("timeMin"))
}

@Test func findsNamesInTheDirectory() async throws {
    let sync = CalendarSync { request in
        #expect(request.url!.absoluteString.hasPrefix("https://people.googleapis.com/v1/people:searchDirectoryPeople?"))
        #expect(request.url!.query!.contains("query=ann%40co.com"))
        #expect(request.timeoutInterval == 5)
        return (Data("""
        {"people":[{"names":[{"displayName":"Joann Ray"}],"emailAddresses":[{"value":"ann@co.com.au"}]},
                   {"names":[{"displayName":"Ann Lee"}],"emailAddresses":[{"value":"Ann@co.com"}]}]}
        """.utf8), 200)
    }
    #expect(try await sync.directoryName(for: "ann@co.com", accessToken: "x") == "Ann Lee")

    let empty = CalendarSync { _ in (Data("{}".utf8), 200) }
    #expect(try await empty.directoryName(for: "ann@co.com", accessToken: "x") == nil)
}

@Test func tellsWhoTheTextNames() throws {
    func person(_ kind: Change.Kind, _ event: GoogleEvent) -> String? {
        NotificationText(change: Change(kind: kind, event: event), emails: ["me@co.com"]).person
    }
    let invitation = try meeting(extra: #","organizer":{"email":"ann@co.com"},"attendees":[{"email":"me@co.com"}]"#)
    #expect(person(.added, invitation) == "ann@co.com")
    #expect(person(.updated([.reply(Change.Reply(name: "bo@co.com", status: "accepted"))]), invitation) == "bo@co.com")
    #expect(person(.updated([.time]), invitation) == nil)
    #expect(person(.added, try meeting()) == nil)
}

@Test func readsTheCodeOnlyFromItsOwnSignIn() throws {
    let request = SignInRequest(clientID: "1-a.apps.googleusercontent.com")
    func code(_ query: String) throws -> String? {
        try request.code(in: URL(string: "\(request.redirectURI)?\(query)")!)
    }
    #expect(request.redirectURI == "com.googleusercontent.apps.1-a:/oauth2redirect")
    #expect(try code("state=\(request.state)&code=4%2Fc") == "4/c")
    #expect(throws: AuthError.denied) { try code("state=\(request.state)&error=access_denied") }
    #expect(try code("state=other&code=c") == nil)
}

/// Google answers `unauthorized_client` when the sign-in was made with another client ID.
@Test(arguments: ["invalid_grant", "unauthorized_client"])
func unusableSignInIsRecognised(error: String) async throws {
    let auth = GoogleAuth(clientID: "i") { _ in (Data(#"{"error":"\#(error)"}"#.utf8), 400) }
    await #expect(throws: AuthError.signInExpired) { try await auth.refresh("r", now: now) }
}

@Test func readsEmailFromIDToken() {
    let payload = Data(#"{"email":"me@co.com"}"#.utf8).base64URL
    #expect(GoogleAuth.email(inIDToken: "h.\(payload).s") == "me@co.com")
}
