import Foundation
import NotifierCore

@MainActor
@Observable
final class GitHub {
    private(set) var isConnected: Bool
    private(set) var needsNewToken = false
    private(set) var status: GitHubStatus?

    private var calendarSync: CalendarStatusSync {
        didSet {
            if calendarSync != oldValue {
                UserDefaults.standard.set(try? JSONEncoder().encode(calendarSync), forKey: "calendarStatusSync")
            }
        }
    }
    private let accounts: Accounts
    private var client: GitHubClient?
    private var lastWork: Task<Void, Error>?

    init(accounts: Accounts) {
        self.accounts = accounts
        let saved = UserDefaults.standard.data(forKey: "calendarStatusSync")
        calendarSync = saved.flatMap { try? JSONDecoder().decode(CalendarStatusSync.self, from: $0) } ?? CalendarStatusSync()
        let token = Storage.gitHubToken()
        client = token.map { GitHubClient(token: $0, transport: Accounts.transport) }
        isConnected = token != nil
        accounts.readsOutOfOffice = isConnected
    }

    var busyStatus: GitHubStatus? { status.flatMap { $0.isBusy ? $0 : nil } }

    var syncsWithCalendar: Bool { calendarSync.isOn }

    func toggleSync() {
        calendarSync.isOn.toggle()
        Task { await sync() }
    }

    func connect(token: String) async throws {
        let client = GitHubClient(token: token, transport: Accounts.transport)
        let status = try await client.status(now: .now)
        _ = await lastWork?.result
        try Storage.saveGitHubToken(token)
        self.client = client
        self.status = status
        isConnected = true
        accounts.readsOutOfOffice = true
        needsNewToken = false
        await accounts.checkAll()
        await sync()
    }

    /// Clears the status only when the calendar set it.
    func disconnect() async throws {
        defer {
            Storage.removeGitHubToken()
            isConnected = false
            accounts.readsOutOfOffice = false
            needsNewToken = false
            status = nil
            calendarSync.didClear()
        }
        try await run { [self] client in
            // Checks waiting behind this one must not set the status again.
            defer { self.client = nil }
            if let status = try await client.status(now: .now), calendarSync.isOurs(status) { try await client.clear() }
        }
    }

    func setBusy(_ isBusy: Bool) async throws {
        if !isBusy { calendarSync.willTurnOff(now: .now) }
        try await run { [self] client in
            if isBusy {
                try await client.setAway(until: nil)
                calendarSync.didSetAway(until: nil)
                status = .away(until: nil)
            } else {
                try await client.clear()
                calendarSync.didClear()
                status = nil
            }
        }
    }

    func sync() async {
        if let end = status?.end, end <= .now { status = nil }
        try? await run { [self] client in
            let current = try await client.status(now: .now)
            status = current
            let step = calendarSync.nextStep(
                status: current, events: accounts.allOutOfOffice, isComplete: accounts.haveOutOfOffice, now: .now)
            switch step {
            case .setAway(let end):
                calendarSync.willSetAway(until: end)
                try await client.setAway(until: end)
                calendarSync.didSetAway(until: end)
                status = .away(until: end)
            case .clear:
                try await client.clear()
                calendarSync.didClear()
                status = nil
            case nil: break
            }
        }
    }

    /// One at a time, so that a check never undoes what you just clicked.
    private func run(_ work: @escaping @MainActor (GitHubClient) async throws -> Void) async throws {
        let previous = lastWork
        let task = Task {
            _ = await previous?.result
            guard let client else { return }
            do {
                try await work(client)
            } catch {
                if case GitHubError.tokenRejected = error { needsNewToken = true }
                throw error
            }
        }
        lastWork = task
        try await task.value
    }
}
