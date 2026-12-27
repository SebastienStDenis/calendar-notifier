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
    private(set) var states = Storage.loadAccounts()
    private(set) var problems: [String: CheckProblem] = [:]
    private(set) var lastChecked: [String: Date] = [:]
    var readsOutOfOffice = false {
        didSet { if !readsOutOfOffice { outOfOffice = [:] } }
    }
    private var outOfOffice: [String: [OutOfOffice]] = [:]
    /// By account, then by calendar.
    private var upcoming: [String: [String: [GoogleEvent]]] = [:]

    private var emails: Set<String> { Set(states.map(\.email)) }

    private let notifications: Notifications
    private let settings: Settings
    private let auth: GoogleAuth
    private let sync: CalendarSync
    private var accessTokens: [String: GoogleAuth.AccessToken] = [:]
    private var expiredSignIns: Set<String> = []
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
        expiredSignIns.remove(email)
        problems[email] = nil
        if !states.contains(where: { $0.email == email }) {
            let account = AccountState(email: email)
            try save(account)
            states.append(account)
        }
    }

    var needSignIn: Bool { states.contains { needsSignIn($0.email) } }

    func needsSignIn(_ email: String) -> Bool { expiredSignIns.contains(email) }

    var allOutOfOffice: [OutOfOffice] { outOfOffice.values.flatMap { $0 } }

    var haveOutOfOffice: Bool { states.allSatisfy { outOfOffice[$0.email] != nil } }

    var upcomingEvents: [UpcomingEvent] {
        states.flatMap { account in
            account.calendars.filter(\.isOn).flatMap { calendar in
                (upcoming[account.email]?[calendar.id] ?? [])
                    .compactMap {
                        UpcomingEvent(
                            $0, account: account.email, calendarID: calendar.id, color: calendar.color, emails: emails)
                    }
            }
        }
    }

    func remove(_ email: String) {
        states.removeAll { $0.email == email }
        upcoming[email] = nil
        outOfOffice[email] = nil
        accessTokens[email] = nil
        expiredSignIns.remove(email)
        problems[email] = nil
        lastChecked[email] = nil
        Storage.remove(email)
    }

    func toggleCalendar(_ id: String, email: String) throws {
        guard let account = states.firstIndex(where: { $0.email == email }),
              let calendar = states[account].calendars.firstIndex(where: { $0.id == id }) else { return }
        states[account].calendars[calendar].toggle()
        upcoming[email]?[id] = nil
        try save(states[account])
    }

    /// During another check, waits for it and for one more, which sees what changed since it started.
    func checkAll() async {
        shouldCheckAgain = true
        let task = checkTask ?? Task {
            defer { checkTask = nil }
            while shouldCheckAgain {
                shouldCheckAgain = false
                recentlyShown = recentlyShown.filter { $0.value.date > .now - 180 }
                for state in states { await check(state.email) }
            }
        }
        checkTask = task
        await task.value
    }

    func showTest() async -> Bool {
        recentlyShown = [:]
        let upcoming = states.flatMap { state in
            state.calendars.compactMap { calendar in
                calendar.nextEvent(after: .now, emails: emails).map { (state.email, calendar, $0) }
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
        guard states.contains(where: { $0.email == email }) else { return }
        do {
            let token = try await accessToken(for: email)
            let list = try await sync.calendars(accessToken: token)
            guard let index = states.firstIndex(where: { $0.email == email }) else { return }
            let before = states[index].calendars
            states[index].update(with: list)
            if states[index].calendars != before { try save(states[index]) }

            var failed: [String] = []
            if readsOutOfOffice, let main = states[index].calendars.first(where: \.isPrimary) {
                do {
                    let events = try await sync.outOfOffice(in: main.id, accessToken: token, now: .now)
                    guard states.contains(where: { $0.email == email }) else { return }
                    if readsOutOfOffice { outOfOffice[email] = events }
                } catch {
                    Log.failure("check out of office events", error)
                    failed.append("Out of office")
                }
            }
            guard let index = states.firstIndex(where: { $0.email == email }) else { return }
            for calendar in states[index].calendars where calendar.isOn {
                do {
                    try await check(calendar, email: email, token: token)
                    try await loadUpcoming(calendar.id, email: email, token: token)
                } catch {
                    Log.failure("check a calendar", error)
                    failed.append(calendar.name)
                }
            }
            guard states.contains(where: { $0.email == email }) else { return }
            expiredSignIns.remove(email)
            problems[email] = failed.isEmpty ? nil : .explained("Could not check: \(failed.joined(separator: ", "))")
            if failed.isEmpty { lastChecked[email] = .now }
        } catch where !states.contains(where: { $0.email == email }) {
            // The account was removed while Google was answering.
        } catch AuthError.signInExpired {
            problems[email] = nil
            if expiredSignIns.insert(email).inserted {
                await notifications.show(
                    title: "Sign in again",
                    body: "Google signed you out of \(email). Sign in again from the Calendar Notifier menu.")
            }
        } catch {
            if (error as? HTTPError)?.status == 401 { accessTokens[email] = nil }
            Log.failure("check a Google account", error)
            problems[email] = error.explanation.map(CheckProblem.explained) ?? .failed
        }
    }

    private func loadUpcoming(_ id: String, email: String, token: String) async throws {
        let events = try await sync.upcoming(in: id, accessToken: token, now: .now)
        // The calendar may have been switched off, or its account removed, while Google was answering.
        guard states.first(where: { $0.email == email })?.calendars.first(where: { $0.id == id })?.isOn == true else { return }
        upcoming[email, default: [:]][id] = events
    }

    private func check(_ calendar: SavedCalendar, email: String, token: String) async throws {
        var synced = calendar
        let changes = try await sync.run(
            &synced, emails: emails, enabled: settings.enabledTypes, accessToken: token, now: .now)

        // The calendar may have been switched off, or its account removed, while Google was answering.
        guard let account = states.firstIndex(where: { $0.email == email }),
              let index = states[account].calendars.firstIndex(where: { $0.id == calendar.id }),
              states[account].calendars[index].isOn,
              states[account].calendars[index].syncToken == calendar.syncToken else { return }
        states[account].calendars[index] = synced
        let needsSave = unsavedAccounts.contains(email) || calendar.lastSync == nil || synced.events != calendar.events
        let saved = Result { if needsSave { try save(states[account]) } }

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
        let text = NotificationText(change: change, occurrence: occurrence, emails: emails)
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
