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
        case .setAway(let end):
            sync.willSetAway(until: end)
            status = .away(until: end)
            if !answerIsLost { sync.didSetAway(until: end) }
        case .clear:
            status = nil
            sync.didClear()
        case nil: break
        }
        return step
    }

    mutating func turnOnByHand() {
        sync.willSetAway(until: nil)
        status = .away(until: nil)
        sync.didSetAway(until: nil)
    }

    mutating func turnOff(at hour: Double = 0) {
        sync.willTurnOff(now: hours(hour))
        status = nil
        sync.didClear()
    }
}

@Test func followsTheCalendar() {
    var gitHub = Simulation(events: [event(1, 2), event(2, 3)])
    #expect(gitHub.check() == nil)
    #expect(gitHub.check(at: 1) == .setAway(until: hours(3)))
    #expect(gitHub.check(at: 1) == nil)
    gitHub.events = [event(1, 4)]
    #expect(gitHub.check(at: 1) == .setAway(until: hours(4)))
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
    #expect(gitHub.check(at: 5) == .setAway(until: hours(6)))
}

@Test func turningOffIsRememberedUntilTheCalendarLoads() {
    var gitHub = Simulation(events: [event(-1, 2)])
    gitHub.check()
    gitHub.events = []
    gitHub.check(isComplete: false)
    gitHub.turnOff()
    gitHub.events = [event(-1, 2)]
    #expect(gitHub.check(at: 1) == nil)
    gitHub.events = [event(24, 27)]
    #expect(gitHub.check(at: 24) == .setAway(until: hours(27)))
}

@Test func waitsForAllCalendarsBeforeEndingEarlier() {
    var gitHub = Simulation(events: [event(-1, 5), event(-1, 3)])
    gitHub.check()
    gitHub.events = [event(-1, 3)]
    #expect(gitHub.check(isComplete: false) == nil)
    #expect(gitHub.check() == .setAway(until: hours(3)))
}

@Test func clearingOnGitHubCountsAsTurningOff() {
    var gitHub = Simulation(events: [event(-1, 2), event(2, 3)])
    gitHub.check()
    gitHub.status = nil
    #expect(gitHub.check(at: 1) == nil)
    #expect(gitHub.check(at: 2) == .setAway(until: hours(3)))
}

@Test(arguments: [
    GitHubStatus(emoji: "🎯", message: "Focusing", isBusy: false, end: nil),
    GitHubStatus(emoji: "🚪", message: "Away", isBusy: true, end: hours(9)),
    GitHubStatus(emoji: "🚪", message: "Away", isBusy: true, end: nil),
    GitHubStatus(emoji: "🎿", message: "Skiing", isBusy: true, end: hours(2)),
]) func leavesYourOwnStatusAlone(_ yours: GitHubStatus) {
    var gitHub = Simulation(events: [event(-1, 2)])
    gitHub.check()
    gitHub.status = yours
    #expect(gitHub.check(at: 1) == nil)
    gitHub.events = []
    #expect(gitHub.check(at: 1.5) == nil)
    #expect(gitHub.status == yours)
}

@Test func turningOnByHandOutlastsTheEvent() {
    var gitHub = Simulation(events: [event(1, 2), event(10, 12)])
    gitHub.turnOnByHand()
    for hour in [0, 1, 1.5, 2, 9] { #expect(gitHub.check(at: hour) == nil) }
    #expect(gitHub.status.map(gitHub.sync.isOurs) == true)
    gitHub.check(at: 10)
    gitHub.turnOff(at: 10)
    #expect(gitHub.check(at: 11) == nil)
}

@Test func forgetsItsStatusOnceYouReplaceIt() {
    var gitHub = Simulation(events: [])
    gitHub.turnOnByHand()
    gitHub.status = GitHubStatus(emoji: "🎯", message: "Focusing", isBusy: true, end: nil)
    gitHub.check()
    gitHub.status = .away(until: nil)
    #expect(gitHub.status.map(gitHub.sync.isOurs) == false)
}

@Test func turningSyncOffClearsWhatYouTurnedOnByHand() {
    var gitHub = Simulation(events: [])
    gitHub.turnOnByHand()
    gitHub.sync.isOn = false
    #expect(gitHub.check() == .clear)
}

@Test func setsAwayOnceYourOwnStatusIsCleared() {
    var gitHub = Simulation(
        status: GitHubStatus(emoji: "🎯", message: "Focusing", isBusy: true, end: nil), events: [event(-1, 2)])
    #expect(gitHub.check() == nil)
    gitHub.status = nil
    #expect(gitHub.check() == .setAway(until: hours(2)))
}

@Test func replacingTheStatusCountsAsTurningOff() {
    var gitHub = Simulation(events: [event(-1, 2)])
    gitHub.check()
    gitHub.status = GitHubStatus(emoji: "🎯", message: "Focusing", isBusy: true, end: nil)
    gitHub.check()
    gitHub.status = nil
    #expect(gitHub.check() == nil)
}

@Test func clearingYourOwnStatusSkipsTheCurrentEvent() {
    var gitHub = Simulation(
        status: GitHubStatus(emoji: "🎯", message: "Focusing", isBusy: true, end: nil), events: [event(-1, 2), event(5, 6)])
    gitHub.check()
    gitHub.turnOff()
    #expect(gitHub.check(at: 1) == nil)
    #expect(gitHub.check(at: 5) == .setAway(until: hours(6)))
}

@Test func setsAwayOnceYourOwnStatusHasEnded() {
    var gitHub = Simulation(
        status: GitHubStatus(emoji: "🎯", message: "Focusing", isBusy: true, end: hours(1)), events: [event(-1, 2)])
    #expect(gitHub.check() == nil)
    #expect(gitHub.check(at: 1) == .setAway(until: hours(2)))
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
    #expect(gitHub.check() == .setAway(until: hours(2)))
}

@Test func turningSyncOffClearsOnlyItsOwnStatus() {
    var gitHub = Simulation(events: [event(-1, 2)])
    gitHub.check()
    gitHub.sync.isOn = false
    #expect(gitHub.sync.mayHaveStatus(now: now))
    #expect(gitHub.check() == .clear)
    #expect(!gitHub.sync.mayHaveStatus(now: now))
    gitHub.sync.isOn = true
    gitHub.check()
    gitHub.sync.isOn = false
    gitHub.status = GitHubStatus(emoji: "🎿", message: "Skiing", isBusy: true, end: nil)
    #expect(gitHub.check() == nil)
    #expect(!gitHub.sync.mayHaveStatus(now: now))
}

@Test func canTurnBackOnDuringTheEvent() {
    var gitHub = Simulation(events: [event(-1, 2)])
    gitHub.check()
    gitHub.turnOff()
    #expect(CalendarStatusSync.awayEnd(gitHub.events, now: now) == hours(2))
    gitHub.sync.willTurnBackOn()
    #expect(gitHub.check() == .setAway(until: hours(2)))
    #expect(CalendarStatusSync.awayEnd(gitHub.events, now: hours(2)) == nil)
}

@Test func turningSyncBackOnStartsOver() {
    var gitHub = Simulation(events: [event(-1, 2)])
    gitHub.check()
    gitHub.turnOff()
    gitHub.sync.isOn = false
    gitHub.sync.isOn = true
    #expect(gitHub.check() == .setAway(until: hours(2)))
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
        #"{"emojiHTML":"\#(html)","message":"Away","indicatesLimitedAvailability":true,"expiresAt":"2026-12-23T14:00:00Z"}"#
    ) == .away(until: hours(2)))
    #expect(try await read(
        #"{"emojiHTML":"\#(html)","message":"Away","indicatesLimitedAvailability":true,"expiresAt":"2026-12-23T11:00:00Z"}"#
    ) == nil)
    #expect(try await read(#"{"emojiHTML":null,"message":"","indicatesLimitedAvailability":false,"expiresAt":null}"#) == nil)
    #expect(try await read("null") == nil)
    let image = #"<div><img class=\"emoji\" alt=\":octocat:\" src=\"octocat.png\"></div>"#
    #expect(try await read(
        #"{"emoji":":octocat:","emojiHTML":"\#(image)","message":"","indicatesLimitedAvailability":false,"expiresAt":null}"#
    ) == GitHubStatus(emoji: ":octocat:", message: "", isBusy: false, end: nil))
}

@Test(arguments: [hours(2), nil]) func sendsTheStatus(until end: Date?) async throws {
    try await GitHubClient(token: "t") { request in
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        let variables = body["variables"] as! [String: String]
        #expect(variables["message"] == "Away")
        #expect(variables["emoji"] == "🚪")
        #expect(variables["end"] == (end == nil ? nil : "2026-12-23T14:00:00Z"))
        return (Data(#"{"data":{"changeUserStatus":{"clientMutationId":null}}}"#.utf8), 200)
    }.setAway(until: end)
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
