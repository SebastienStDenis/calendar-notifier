import AppKit
import NotifierCore

/// What the line below an account tells you.
enum CheckProblem {
    case failed
    case explained(String)
}

@MainActor
@Observable
final class Accounts {
    /// What a check can change.
    private struct Checked {
        var states = Storage.loadAccounts()
        var problems: [String: CheckProblem] = [:]
        var lastChecked: [String: Date] = [:]
        var expiredSignIns: Set<String> = []
        var outOfOffice: [String: [OutOfOffice]] = [:]
        /// By account, then by calendar.
        var upcoming: [String: [String: [GoogleEvent]]] = [:]

        var emails: Set<String> { Set(states.map(\.email)) }

        var haveOutOfOffice: Bool { states.allSatisfy { outOfOffice[$0.email] != nil } }
    }

    private var results = Results(Checked())

    private var latest: Checked {
        get { results.latest }
        set { results.latest = newValue }
    }

    var readsOutOfOffice = false {
        didSet { if !readsOutOfOffice { latest.outOfOffice = [:] } }
    }

    private let notifications: Notifications
    private let settings: Settings
    private let auth: GoogleAuth
    private let sync: CalendarSync
    private var accessTokens: [String: GoogleAuth.AccessToken] = [:]
    private var googleSignIn: GoogleSignIn?
    private var checkTask: Task<Void, Never>?
    private var shouldCheckAgain = false
    /// The same event can be on several calendars. One notification is enough.
    private var recentlyShown: [String: (calendar: String, date: Date)] = [:]
    private var unsavedAccounts: Set<String> = []
    private var directoryNames: [String: String] = [:]

    private static let clientID = "619721287103-et4sv6rvbtnqgbbg4ec0rhg861jlsha8.apps.googleusercontent.com"

    /// The shared session saves answers and access tokens in the Caches folder.
    private nonisolated static let session = URLSession(configuration: .ephemeral)

    static let transport: Transport = { request in
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    init(notifications: Notifications, settings: Settings) {
        self.notifications = notifications
        self.settings = settings
        auth = GoogleAuth(clientID: Self.clientID, transport: Self.transport)
        sync = CalendarSync(transport: Self.transport)
    }

    func finishSignIn(_ url: URL) -> Bool { googleSignIn?.receive(url) ?? false }

    func signIn() async throws {
        googleSignIn?.cancel()
        let signIn = GoogleSignIn(clientID: Self.clientID)
        googleSignIn = signIn
        let (email, refreshToken) = try await auth.exchange(code: signIn.code(), for: signIn.request)

        try Storage.saveRefreshToken(refreshToken, for: email)
        accessTokens[email] = nil
        latest.expiredSignIns.remove(email)
        latest.problems[email] = nil
        if !latest.states.contains(where: { $0.email == email }) {
            let account = AccountState(email: email)
            try save(account)
            latest.states.append(account)
        }
        results.release()
    }

    var states: [AccountState] { results.shown.states }

    var problems: [String: CheckProblem] { results.shown.problems }

    var lastChecked: [String: Date] { results.shown.lastChecked }

    var needSignIn: Bool { states.contains { needsSignIn($0.email) } }

    func needsSignIn(_ email: String) -> Bool { results.shown.expiredSignIns.contains(email) }

    var allOutOfOffice: [OutOfOffice] { latest.outOfOffice.values.flatMap { $0 } }

    var haveOutOfOffice: Bool { latest.haveOutOfOffice }

    var showsOutOfOffice: Bool { results.shown.haveOutOfOffice }

    var upcomingEvents: [UpcomingEvent] {
        let shown = results.shown
        let emails = shown.emails
        return shown.states.flatMap { account in
            account.calendars.filter(\.isOn).flatMap { calendar in
                (shown.upcoming[account.email]?[calendar.id] ?? [])
                    .compactMap {
                        UpcomingEvent(
                            $0, account: account.email, calendarID: calendar.id, color: calendar.color, emails: emails)
                    }
            }
        }
    }

    func holdResults() { results.hold() }

    func releaseResults() { results.release() }

    func remove(_ email: String) {
        latest.states.removeAll { $0.email == email }
        latest.upcoming[email] = nil
        latest.outOfOffice[email] = nil
        accessTokens[email] = nil
        latest.expiredSignIns.remove(email)
        latest.problems[email] = nil
        latest.lastChecked[email] = nil
        results.release()
        Storage.remove(email)
    }

    func toggleCalendar(_ id: String, email: String) throws {
        guard let account = latest.states.firstIndex(where: { $0.email == email }),
              let calendar = latest.states[account].calendars.firstIndex(where: { $0.id == id }) else { return }
        latest.states[account].calendars[calendar].toggle()
        latest.upcoming[email]?[id] = nil
        results.release()
        try save(latest.states[account])
    }

    /// During another check, waits for it and for one more, which sees what changed since it started.
    func checkAll() async {
        shouldCheckAgain = true
        let task = checkTask ?? Task {
            defer { checkTask = nil }
            while shouldCheckAgain {
                shouldCheckAgain = false
                recentlyShown = recentlyShown.filter { $0.value.date > .now - 180 }
                for state in latest.states { await check(state.email) }
            }
        }
        checkTask = task
        await task.value
    }

    func showTest() async -> Bool {
        recentlyShown = [:]
        let upcoming = latest.states.flatMap { state in
            state.calendars.compactMap { calendar in
                calendar.nextEvent(after: .now, emails: latest.emails).map { (state.email, calendar, $0) }
            }
        }
        guard let (email, calendar, event) = upcoming.min(by: { $0.2.start!.date < $1.2.start!.date })
        else { return false }
        await show(Change(kind: .added, event: event), occurrence: nil, calendar: calendar, email: email)
        return true
    }

    private func save(_ account: AccountState) throws {
        unsavedAccounts.insert(account.email)
        try Storage.save(account)
        unsavedAccounts.remove(account.email)
    }

    private func check(_ email: String) async {
        guard latest.states.contains(where: { $0.email == email }) else { return }
        do {
            let token = try await accessToken(for: email)
            let list = try await sync.calendars(accessToken: token)
            guard let index = latest.states.firstIndex(where: { $0.email == email }) else { return }
            let before = latest.states[index].calendars
            latest.states[index].update(with: list)
            if latest.states[index].calendars != before { try save(latest.states[index]) }

            var failed: [String] = []
            if readsOutOfOffice, let main = latest.states[index].calendars.first(where: \.isPrimary) {
                do {
                    let events = try await sync.outOfOffice(in: main.id, accessToken: token, now: .now)
                    guard latest.states.contains(where: { $0.email == email }) else { return }
                    if readsOutOfOffice { latest.outOfOffice[email] = events }
                } catch {
                    Log.failure("check out of office events", error)
                    failed.append("Out of office")
                }
            }
            guard let index = latest.states.firstIndex(where: { $0.email == email }) else { return }
            for calendar in latest.states[index].calendars where calendar.isOn {
                do {
                    try await check(calendar, email: email, token: token)
                    try await loadUpcoming(calendar.id, email: email, token: token)
                } catch {
                    Log.failure("check a calendar", error)
                    failed.append(calendar.name)
                }
            }
            guard latest.states.contains(where: { $0.email == email }) else { return }
            latest.expiredSignIns.remove(email)
            latest.problems[email] = failed.isEmpty ? nil : .explained("Could not check: \(failed.joined(separator: ", "))")
            if failed.isEmpty { latest.lastChecked[email] = .now }
        } catch where !latest.states.contains(where: { $0.email == email }) {
            // The account was removed while Google was answering.
        } catch AuthError.signInExpired {
            latest.problems[email] = nil
            if latest.expiredSignIns.insert(email).inserted {
                await notifications.show(
                    title: "Sign in again",
                    body: "Google signed you out of \(email). Sign in again from the Calendar Notifier menu.")
            }
        } catch {
            if (error as? HTTPError)?.status == 401 { accessTokens[email] = nil }
            Log.failure("check a Google account", error)
            latest.problems[email] = error.explanation.map(CheckProblem.explained) ?? .failed
        }
    }

    private func loadUpcoming(_ id: String, email: String, token: String) async throws {
        let events = try await sync.upcoming(in: id, accessToken: token, now: .now)
        // The calendar may have been switched off, or its account removed, while Google was answering.
        guard latest.states.first(where: { $0.email == email })?.calendars.first(where: { $0.id == id })?.isOn == true else { return }
        latest.upcoming[email, default: [:]][id] = events
    }

    private func check(_ calendar: SavedCalendar, email: String, token: String) async throws {
        var synced = calendar
        let changes = try await sync.run(
            &synced, emails: latest.emails, enabled: settings.enabledTypes, accessToken: token, now: .now)

        // The calendar may have been switched off, or its account removed, while Google was answering.
        guard let account = latest.states.firstIndex(where: { $0.email == email }),
              let index = latest.states[account].calendars.firstIndex(where: { $0.id == calendar.id }),
              latest.states[account].calendars[index].isOn,
              latest.states[account].calendars[index].syncToken == calendar.syncToken else { return }
        latest.states[account].calendars[index] = synced
        let needsSave = unsavedAccounts.contains(email) || calendar.lastSync == nil || synced.events != calendar.events
        let saved = Result { if needsSave { try save(latest.states[account]) } }

        for change in changes {
            var occurrence: GoogleEvent?
            if change.event.isSeries, change.kind != .cancelled {
                do {
                    occurrence = try await sync.nextOccurrence(
                        of: change.event.id, in: calendar.id, accessToken: token, now: .now)
                    if occurrence == nil, change.kind == .added { continue }
                } catch {}
            }
            await show(change, occurrence: occurrence, calendar: calendar, email: email)
        }
        try saved.get()
    }

    private func show(_ change: Change, occurrence: GoogleEvent?, calendar: SavedCalendar, email: String) async {
        let text = NotificationText(change: change, occurrence: occurrence, emails: latest.emails)
        // Another calendar's copy can leave out the guests, so it wouldn't say it is an invitation.
        let action = change.kind == .added ? "" : text.subtitle
        let key = [change.event.iCalUID ?? change.event.id, text.title, action, text.body].joined(separator: "\n")
        let source = "\(email)\n\(calendar.id)"
        if let shown = recentlyShown[key], shown.calendar != source { return }
        recentlyShown[key] = (source, .now)

        var subtitle = text.subtitle
        if let person = text.person, person.contains("@"), let name = await directoryName(for: person, account: email) {
            subtitle = subtitle.replacingOccurrences(of: person, with: name)
        }
        let event = occurrence ?? change.event
        let googleURL = change.kind == .cancelled
            ? event.googleCalendarDayURL(account: email)
            : event.googleCalendarURL(account: email, calendarID: calendar.id)
        await notifications.show(
            title: text.title, subtitle: subtitle, body: text.body,
            notionLink: NotionCalendarLink(event: event), googleURL: googleURL)
    }

    private func directoryName(for person: String, account: String) async -> String? {
        if let name = directoryNames[person] { return name }
        guard let token = try? await accessToken(for: account) else { return nil }
        directoryNames[person] = try? await sync.directoryName(for: person, accessToken: token)
        return directoryNames[person]
    }

    private func accessToken(for email: String) async throws -> String {
        if let token = accessTokens[email], token.expires > .now { return token.value }
        guard let refreshToken = try Storage.refreshToken(for: email) else { throw AuthError.signInExpired }
        let token = try await auth.refresh(refreshToken, now: .now)
        accessTokens[email] = token
        return token.value
    }
}
