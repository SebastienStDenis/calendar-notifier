import Foundation
import Testing
@testable import NotifierCore

private let now = ISO8601DateFormatter().date(from: "2026-12-23T12:00:00Z")!

private func hours(_ count: Double) -> Date { now.addingTimeInterval(count * 3600) }

private func event(_ start: Double, _ end: Double) -> OutOfOffice { OutOfOffice(start: hours(start), end: hours(end)) }

/// Runs checks against a pretend GitHub status.
private struct Simulation {
    var sync = {
        var sync = CalendarStatusSync()
        sync.isOn = true
        return sync
    }()
    var status: GitHubStatus?
    var events: [OutOfOffice]

    @discardableResult
    mutating func check(at hour: Double = 0, isComplete: Bool = true, answerIsLost: Bool = false) -> CalendarStatusSync.Step? {
        if let end = status?.end, end <= hours(hour) { status = nil }
        let step = sync.nextStep(status: status, events: events, isComplete: isComplete, now: hours(hour))
        switch step {
        case .setBusy(let end):
            sync.willSetBusy(until: end)
            status = .busy(until: end)
            if !answerIsLost { sync.didSetBusy(until: end) }
        case .clear:
            status = nil
            sync.didClear()
        case nil: break
        }
        return step
    }

    mutating func turnOff(at hour: Double = 0, isComplete: Bool = true) {
        sync.willTurnOff(events, isComplete: isComplete, now: hours(hour))
        status = nil
        sync.didClear()
    }
}

@Test func followsTheCalendar() {
    var gitHub = Simulation(events: [event(1, 2), event(2, 3)])
    #expect(gitHub.check() == nil)
    #expect(gitHub.check(at: 1) == .setBusy(until: hours(3)))
    #expect(gitHub.check(at: 1) == nil)
    gitHub.events = [event(1, 4)]
    #expect(gitHub.check(at: 1) == .setBusy(until: hours(4)))
    gitHub.events = []
    #expect(gitHub.check(at: 2, isComplete: false) == nil)
    #expect(gitHub.check(at: 2) == .clear)
}

@Test func turningOffLastsForTheCurrentEventOnly() {
    var gitHub = Simulation(events: [event(-1, 2), event(5, 6)])
    gitHub.check()
    gitHub.turnOff()
    #expect(gitHub.check() == nil)
    gitHub.events[0].end = hours(3)
    #expect(gitHub.check(at: 2.5) == nil)
    #expect(gitHub.check(at: 5) == .setBusy(until: hours(6)))
}

@Test func turningOffIsRememberedUntilTheCalendarLoads() {
    var gitHub = Simulation(events: [event(-1, 2)])
    gitHub.check()
    gitHub.events = []
    gitHub.check(isComplete: false)
    gitHub.turnOff(isComplete: false)
    gitHub.events = [event(-1, 2)]
    #expect(gitHub.check(at: 1) == nil)
    gitHub.events = [event(24, 27)]
    #expect(gitHub.check(at: 24) == .setBusy(until: hours(27)))
}

@Test func clearingOutsideAnEventDoesNotSkipOneAddedLater() {
    var gitHub = Simulation(status: .busy(until: nil), events: [])
    gitHub.check()
    gitHub.turnOff()
    gitHub.events = [event(-1, 2)]
    #expect(gitHub.check() == .setBusy(until: hours(2)))
}

@Test func deletingTheSkippedEventDoesNotSkipANewOne() {
    var gitHub = Simulation(events: [event(-1, 2)])
    gitHub.check()
    gitHub.turnOff()
    gitHub.events = []
    #expect(gitHub.check() == nil)
    gitHub.events = [event(-1, 3)]
    #expect(gitHub.check() == .setBusy(until: hours(3)))
}

@Test func waitsForAllCalendarsBeforeEndingEarlier() {
    var gitHub = Simulation(events: [event(-1, 5), event(-1, 3)])
    gitHub.check()
    gitHub.events = [event(-1, 3)]
    #expect(gitHub.check(isComplete: false) == nil)
    #expect(gitHub.check() == .setBusy(until: hours(3)))
}

@Test func clearingOnGitHubCountsAsTurningOff() {
    var gitHub = Simulation(events: [event(-1, 2), event(2, 3)])
    gitHub.check()
    gitHub.status = nil
    #expect(gitHub.check(at: 1) == nil)
    #expect(gitHub.check(at: 2) == .setBusy(until: hours(3)))
}

@Test(arguments: [
    GitHubStatus(emoji: "🚪", message: "", isBusy: true, end: hours(9)),
    GitHubStatus(emoji: "🚪", message: "", isBusy: true, end: nil),
    GitHubStatus(emoji: "🎿", message: "Skiing", isBusy: true, end: hours(2)),
]) func leavesYourOwnBusyAlone(_ yours: GitHubStatus) {
    var gitHub = Simulation(events: [event(-1, 2)])
    gitHub.check()
    gitHub.status = yours
    #expect(gitHub.check(at: 1) == nil)
    gitHub.events = []
    #expect(gitHub.check(at: 1.5) == nil)
    #expect(gitHub.status == yours)
}

@Test func forgetsItsStatusOnceYouReplaceIt() {
    var gitHub = Simulation(events: [event(-1, 2)])
    gitHub.check()
    gitHub.status = GitHubStatus(emoji: "🎯", message: "Focusing", isBusy: true, end: nil)
    gitHub.check()
    gitHub.status = .busy(until: hours(2))
    gitHub.events = []
    #expect(gitHub.check() == nil)
}

@Test func offersBusyOnlyWhileYouSkipTheEvent() {
    var gitHub = Simulation(events: [event(-1, 2), event(5, 6)])
    #expect(!gitHub.sync.needsYouToSetBusy(gitHub.events, now: now))
    gitHub.check()
    gitHub.turnOff()
    #expect(gitHub.sync.needsYouToSetBusy(gitHub.events, now: now))
    #expect(!gitHub.sync.needsYouToSetBusy(gitHub.events, now: hours(2)))
    #expect(!gitHub.sync.needsYouToSetBusy(gitHub.events, now: hours(5)))
}

@Test func replacesAStatusThatIsNotBusy() {
    var gitHub = Simulation(
        status: GitHubStatus(emoji: "🎯", message: "Focusing", isBusy: false, end: nil), events: [event(1, 2)])
    #expect(gitHub.check() == nil)
    #expect(gitHub.check(at: 1) == .setBusy(until: hours(2)))
}

@Test(arguments: [nil, GitHubStatus(emoji: "🎯", message: "Focusing", isBusy: false, end: nil)])
func turningOffBusySetElsewhereSkipsTheCurrentEvent(status: GitHubStatus?) {
    var gitHub = Simulation(
        status: GitHubStatus(emoji: "🎯", message: "Focusing", isBusy: true, end: nil), events: [event(-1, 2), event(5, 6)])
    #expect(gitHub.check() == nil)
    #expect(!gitHub.sync.needsYouToSetBusy(gitHub.events, now: now))
    gitHub.status = status
    #expect(gitHub.check() == nil)
    #expect(gitHub.sync.needsYouToSetBusy(gitHub.events, now: now))
    #expect(!gitHub.sync.needsYouToSetBusy(gitHub.events, now: hours(2)))
    #expect(gitHub.check(at: 5) == .setBusy(until: hours(6)))
}

@Test func clearingYourOwnStatusSkipsTheCurrentEvent() {
    var gitHub = Simulation(
        status: GitHubStatus(emoji: "🎯", message: "Focusing", isBusy: true, end: nil), events: [event(-1, 2), event(5, 6)])
    gitHub.check()
    gitHub.turnOff()
    #expect(gitHub.check(at: 1) == nil)
    #expect(gitHub.check(at: 5) == .setBusy(until: hours(6)))
}

@Test func setsBusyOnceYourOwnStatusHasEnded() {
    var gitHub = Simulation(
        status: GitHubStatus(emoji: "🎯", message: "Focusing", isBusy: true, end: hours(1)), events: [event(-1, 2)])
    #expect(gitHub.check() == nil)
    #expect(gitHub.check(at: 1) == .setBusy(until: hours(2)))
}

@Test func recognizesItsStatusWhenTheAnswerWasLost() {
    var gitHub = Simulation(events: [event(-1, 2)])
    gitHub.check(answerIsLost: true)
    gitHub.events = []
    #expect(gitHub.check(at: 1) == .clear)
}

@Test func triesAgainWhenGitHubNeverGotTheStatus() {
    var gitHub = Simulation(events: [event(-1, 2)])
    gitHub.check(answerIsLost: true)
    gitHub.status = nil
    #expect(gitHub.check() == .setBusy(until: hours(2)))
}

@Test func doesNothingWhileSyncIsOff() {
    var gitHub = Simulation(events: [event(-1, 2)])
    gitHub.sync.isOn = false
    #expect(gitHub.check() == nil)
    gitHub.sync.isOn = true
    gitHub.check()
    gitHub.sync.isOn = false
    gitHub.events = []
    #expect(gitHub.check() == nil)
    gitHub.sync.isOn = true
    #expect(gitHub.check() == .clear)
}

@Test func offersBusyWhileSyncIsOff() {
    var gitHub = Simulation(events: [event(1, 2)])
    gitHub.sync.isOn = false
    #expect(!gitHub.sync.needsYouToSetBusy(gitHub.events, now: now))
    #expect(gitHub.sync.needsYouToSetBusy(gitHub.events, now: hours(1)))
    gitHub.sync.isOn = true
    #expect(!gitHub.sync.needsYouToSetBusy(gitHub.events, now: hours(1)))
}

@Test func wantsBusyOnlyDuringAnEventYouDidNotSkip() {
    var gitHub = Simulation(events: [event(1, 2), event(5, 6)])
    #expect(!gitHub.sync.wantsBusy(gitHub.events, now: now))
    #expect(gitHub.sync.wantsBusy(gitHub.events, now: hours(1)))
    gitHub.check(at: 1)
    gitHub.turnOff(at: 1)
    #expect(!gitHub.sync.wantsBusy(gitHub.events, now: hours(1.5)))
    #expect(gitHub.sync.wantsBusy(gitHub.events, now: hours(5)))
    gitHub.sync.isOn = false
    #expect(!gitHub.sync.wantsBusy(gitHub.events, now: hours(5)))
}

@Test func canTurnBackOnDuringTheEvent() {
    var gitHub = Simulation(events: [event(-1, 2)])
    gitHub.check()
    gitHub.turnOff()
    #expect(CalendarStatusSync.busyEnd(gitHub.events, now: now) == hours(2))
    gitHub.sync.willTurnBackOn()
    #expect(gitHub.check() == .setBusy(until: hours(2)))
    #expect(CalendarStatusSync.busyEnd(gitHub.events, now: hours(2)) == nil)
}

@Test func turningSyncBackOnStartsOver() {
    var gitHub = Simulation(events: [event(-1, 2)])
    gitHub.check()
    gitHub.turnOff()
    gitHub.sync.isOn = false
    gitHub.sync.isOn = true
    #expect(gitHub.check() == .setBusy(until: hours(2)))
}

@Test func readsTheStatus() async throws {
    func read(_ status: String) async throws -> GitHubStatus? {
        try await GitHubClient(token: "t") { request in
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer t")
            return (Data(#"{"data":{"viewer":{"status":\#(status)}}}"#.utf8), 200)
        }.status(now: now)
    }
    let html = #"<div><g-emoji class=\"g-emoji\" alias=\"door\">🚪</g-emoji></div>"#
    #expect(try await read(
        #"{"emojiHTML":"\#(html)","message":null,"indicatesLimitedAvailability":true,"expiresAt":"2026-12-23T14:00:00Z"}"#
    ) == .busy(until: hours(2)))
    #expect(try await read(
        #"{"emojiHTML":"\#(html)","message":null,"indicatesLimitedAvailability":true,"expiresAt":"2026-12-23T11:00:00Z"}"#
    ) == nil)
    #expect(try await read("null") == nil)
}

@Test func readsTheAccountName() async throws {
    let name = try await GitHubClient(token: "t") { _ in
        (Data(#"{"data":{"viewer":{"login":"octocat"}}}"#.utf8), 200)
    }.accountName()
    #expect(name == "octocat")
}

@Test func sendsTheStatus() async throws {
    try await GitHubClient(token: "t") { request in
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        let variables = body["variables"] as! [String: String]
        #expect((body["query"] as! String).contains(#"message: """#))
        #expect(variables["emoji"] == ":door:")
        #expect(variables["end"] == "2026-12-23T14:00:00Z")
        return (Data(#"{"data":{"changeUserStatus":{"clientMutationId":null}}}"#.utf8), 200)
    }.setBusy(until: hours(2))
}

@Test func sendsAStatusWithoutAnEnd() async throws {
    try await GitHubClient(token: "t") { request in
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        #expect((body["variables"] as! [String: Any])["end"] is NSNull)
        return (Data(#"{"data":{"changeUserStatus":{"clientMutationId":null}}}"#.utf8), 200)
    }.setBusy(until: nil)
}

@Test(arguments: [
    (#"{"data":null,"errors":[{"type":"INSUFFICIENT_SCOPES","message":"no"}]}"#, 200, true),
    (#"{"message":"Bad credentials"}"#, 401, true),
    (#"{"data":null,"errors":[{"message":"no"}]}"#, 200, false),
    ("", 502, false),
]) func tellsABadTokenFromAProblem(body: String, status: Int, isTokenBad: Bool) async throws {
    do {
        try await GitHubClient(token: "t") { _ in (Data(body.utf8), status) }.clear()
        Issue.record("Expected an error")
    } catch GitHubError.tokenRejected {
        #expect(isTokenBad)
    } catch GitHubError.failed {
        #expect(!isTokenBad)
    }
}

@Test func explainsAStatusScopedToAnOrganization() async throws {
    let message = "Although you appear to have the correct authorization credentials, the `octo-org` organization has "
        + "enabled OAuth App access restrictions, meaning that data access to third-parties is limited."
    let body = #"{"data":null,"errors":[{"type":"FORBIDDEN","message":"\#(message)"}]}"#
    do {
        try await GitHubClient(token: "t") { _ in (Data(body.utf8), 200) }.clear()
        Issue.record("Expected an error")
    } catch GitHubError.statusRestricted {}
}

@Test func readsAllPagesOfOutOfOfficeEvents() async throws {
    let sync = CalendarSync { request in
        let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(query.contains(URLQueryItem(name: "eventTypes", value: "outOfOffice")))
        #expect(query.contains(URLQueryItem(name: "singleEvents", value: "true")))
        guard query.contains(URLQueryItem(name: "pageToken", value: "2")) else {
            return (Data(#"{"items":[],"nextPageToken":"2"}"#.utf8), 200)
        }
        return (Data("""
        {"items":[{"id":"a","start":{"dateTime":"2026-12-23T11:00:00Z"},"end":{"dateTime":"2026-12-23T14:00:00Z"}}]}
        """.utf8), 200)
    }
    #expect(try await sync.outOfOffice(in: "me@co.com", accessToken: "t", now: now) == [event(-1, 2)])
}
