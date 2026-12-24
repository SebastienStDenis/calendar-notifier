import Foundation
import NotifierCore

@MainActor
@Observable
final class GitHub {
    private(set) var status: GitHubStatus?

    private var calendarSync: CalendarStatusSync {
        didSet {
            if calendarSync != oldValue {
                UserDefaults.standard.set(try? JSONEncoder().encode(calendarSync), forKey: "calendarStatusSync")
            }
        }
    }
    private var isTokenRejected = false
    private let accounts: Accounts
    private var client: GitHubClient?
    private var lastWork: Task<Void, Error>?

    init(accounts: Accounts) {
        self.accounts = accounts
        let saved = UserDefaults.standard.data(forKey: "calendarStatusSync")
        calendarSync = saved.flatMap { try? JSONDecoder().decode(CalendarStatusSync.self, from: $0) } ?? CalendarStatusSync()
        client = Storage.gitHubToken().map { GitHubClient(token: $0, transport: Accounts.transport) }
        updateLookups()
    }

    var needsToken: Bool { isOn && (client == nil || isTokenRejected) }

    var isBusy: Bool { status?.isBusy == true }

    var isOn: Bool { calendarSync.isOn }

    /// False when the status was set outside this app.
    var isStatusOurs: Bool { status.map(calendarSync.isOurs) == true }

    /// Waits for the calendars, which tell when it should end.
    var canSetAway: Bool { isOn && !needsToken && !isStatusOurs && accounts.haveOutOfOffice }

    func toggle() {
        calendarSync.isOn.toggle()
        updateLookups()
        Task {
            if isOn { await accounts.checkAll() }
            await sync()
        }
    }

    func connect(token: String) async throws {
        let client = GitHubClient(token: token, transport: Accounts.transport)
        let status = try await client.status(now: .now)
        _ = await lastWork?.result
        try Storage.saveGitHubToken(token)
        self.client = client
        self.status = status
        isTokenRejected = false
        updateLookups()
        await accounts.checkAll()
        await sync()
    }

    /// Leaves a status you haven't seen yet alone.
    func clear() async throws {
        let shown = status
        try await run { [self] client in
            calendarSync.willTurnOff(now: .now)
            let current = try await client.status(now: .now)
            guard let current, current == shown || calendarSync.isOurs(current) else {
                status = current
                return
            }
            try await clear(client)
        }
    }

    /// Ends with the event you are in. Outside of events, it stays until you clear it.
    func setAway() async throws {
        try await run { [self] client in
            guard isOn else { return }
            calendarSync.willTurnBackOn()
            try await setAway(until: CalendarStatusSync.awayEnd(accounts.allOutOfOffice, now: .now), client)
        }
    }

    func sync() async {
        if let end = status?.end, end <= .now { status = nil }
        try? await run { [self] client in
            guard isOn || (calendarSync.mayHaveStatus(now: .now) && !isTokenRejected) else {
                status = nil
                return
            }
            let current = try await client.status(now: .now)
            status = current
            let step = calendarSync.nextStep(
                status: current, events: accounts.allOutOfOffice, isComplete: accounts.haveOutOfOffice, now: .now)
            switch step {
            case .setAway(let end):
                try await setAway(until: end, client)
            case .clear:
                try await clear(client)
            case nil:
                if !isOn { status = nil }
            }
        }
    }

    private func setAway(until end: Date?, _ client: GitHubClient) async throws {
        calendarSync.willSetAway(until: end)
        try await client.setAway(until: end)
        calendarSync.didSetAway(until: end)
        status = .away(until: end)
    }

    private func clear(_ client: GitHubClient) async throws {
        try await client.clear()
        calendarSync.didClear()
        status = nil
    }

    private func updateLookups() { accounts.readsOutOfOffice = isOn && client != nil }

    /// One at a time, so that a check never undoes what you just clicked.
    private func run(_ work: @escaping @MainActor (GitHubClient) async throws -> Void) async throws {
        let previous = lastWork
        let task = Task {
            _ = await previous?.result
            guard let client else { return }
            do {
                try await work(client)
            } catch {
                if case GitHubError.tokenRejected = error {
                    isTokenRejected = true
                    status = nil
                }
                throw error
            }
        }
        lastWork = task
        try await task.value
    }
}
