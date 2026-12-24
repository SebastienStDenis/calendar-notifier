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
    private var setsBusyOnceConnected = false
    private let accounts: Accounts
    private var client: GitHubClient?
    private var lastWork: Task<Void, Error>?
    private var disconnectCount = 0

    init(accounts: Accounts) {
        self.accounts = accounts
        let saved = UserDefaults.standard.data(forKey: "calendarStatusSync")
        calendarSync = saved.flatMap { try? JSONDecoder().decode(CalendarStatusSync.self, from: $0) } ?? CalendarStatusSync()
        let token = Storage.gitHubToken()
        client = token.map { GitHubClient(token: $0, transport: Accounts.transport) }
        accounts.readsOutOfOffice = isConnected
    }

    var isConnected: Bool { client != nil }

    var needsToken: Bool { isTokenRejected || !isConnected && (syncsWithCalendar || setsBusyOnceConnected) }

    var isBusy: Bool { status?.isBusy == true }

    var wantsBusy: Bool { isBusy || setsBusyOnceConnected }

    var syncsWithCalendar: Bool { calendarSync.isOn }

    func toggleSync() {
        calendarSync.isOn.toggle()
        Task { await sync() }
    }

    func connect(token: String) async throws {
        let disconnectsBefore = disconnectCount
        let client = GitHubClient(token: token, transport: Accounts.transport)
        let status = try await client.status(now: .now)
        _ = await lastWork?.result
        guard disconnectCount == disconnectsBefore else { return }
        try Storage.saveGitHubToken(token)
        self.client = client
        self.status = status
        accounts.readsOutOfOffice = true
        isTokenRejected = false
        if setsBusyOnceConnected {
            setsBusyOnceConnected = false
            try await setBusy(true)
        }
        await accounts.checkAll()
        await sync()
    }

    /// Clears the status only when the calendar set it.
    func disconnect() async throws {
        disconnectCount += 1
        defer {
            Storage.removeGitHubToken()
            accounts.readsOutOfOffice = false
            isTokenRejected = false
            calendarSync.isOn = false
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
        guard isConnected else {
            setsBusyOnceConnected = isBusy
            return
        }
        try await run { [self] client in
            if isBusy {
                try await client.setAway(until: nil)
                calendarSync.didSetAway(until: nil)
                status = .away(until: nil)
            } else {
                if self.isBusy { calendarSync.willTurnOff(now: .now) }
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
                if case GitHubError.tokenRejected = error { isTokenRejected = true }
                throw error
            }
        }
        lastWork = task
        try await task.value
    }
}
