import Foundation
import NotifierCore

@MainActor
@Observable
final class GitHub {
    private(set) var status: GitHubStatus?
    /// The code to enter on GitHub while connecting.
    private(set) var signInCode: String?

    private(set) var accountName = UserDefaults.standard.string(forKey: "gitHubAccountName") {
        didSet { UserDefaults.standard.set(accountName, forKey: "gitHubAccountName") }
    }

    private var calendarSync: CalendarStatusSync {
        didSet {
            if calendarSync != oldValue {
                UserDefaults.standard.set(try? JSONEncoder().encode(calendarSync), forKey: "calendarStatusSync")
            }
        }
    }
    private var needsYouToSetBusy = false
    private var isTokenRejected = false
    private let accounts: Accounts
    private var client: GitHubClient?
    private var lastWork: Task<Void, Error>?
    private var signInTask: Task<String?, Error>?
    private let signIn = GitHubSignIn(clientID: "Ov23li86vQPTirCi8KrP", transport: Accounts.transport)

    init(accounts: Accounts) {
        self.accounts = accounts
        let saved = UserDefaults.standard.data(forKey: "calendarStatusSync")
        calendarSync = saved.flatMap { try? JSONDecoder().decode(CalendarStatusSync.self, from: $0) } ?? CalendarStatusSync()
        client = Storage.gitHubToken().map { GitHubClient(token: $0, transport: Accounts.transport) }
        updateLookups()
    }

    var isConnected: Bool { client != nil && !isTokenRejected }

    var needsToken: Bool { isOn && !isConnected }

    var isRequestingCode: Bool { signInTask != nil && signInCode == nil }

    var isBusy: Bool { isOn && status?.isBusy == true }

    var isNotBusy: Bool { isOn && isConnected && !isBusy }

    /// You are out of office, but the app won't set busy by itself.
    var offersBusy: Bool { isNotBusy && needsYouToSetBusy }

    var isOn: Bool { calendarSync.isOn }

    /// Waits for the calendars, which tell when it should end.
    var canSetBusy: Bool { accounts.haveOutOfOffice }

    func toggle() async {
        calendarSync.isOn.toggle()
        status = nil
        needsYouToSetBusy = false
        updateLookups()
        if !isOn {
            cancelConnecting()
        } else if isConnected {
            await sync()
            if isConnected { await checkCalendarsAndSync() }
        }
    }

    func connect() async throws {
        guard signInTask == nil else { return }
        let task = Task {
            let code = try await signIn.requestCode()
            try Task.checkCancellation()
            signInCode = code.user_code
            let token = try await signIn.token(for: code)
            _ = await lastWork?.result
            return token
        }
        signInTask = task
        do {
            defer {
                if signInTask == task {
                    signInTask = nil
                    signInCode = nil
                }
            }
            guard let token = try await task.value, !task.isCancelled else { return }
            try Storage.saveGitHubToken(token)
            accountName = nil
            client = GitHubClient(token: token, transport: Accounts.transport)
            isTokenRejected = false
        } catch where task.isCancelled { return }
        updateLookups()
        await loadAccountName()
        await checkCalendarsAndSync()
    }

    func loadAccountName() async {
        let name = try? await client?.accountName()
        guard client != nil else { return }
        accountName = name
    }

    /// Also turns syncing off, so that the app does not ask you to connect again.
    func disconnect() async {
        Storage.removeGitHubToken()
        UserDefaults.standard.removeObject(forKey: "gitHubAccountName")
        client = nil
        if isOn { await toggle() }
    }

    func cancelConnecting() {
        signInTask?.cancel()
        signInTask = nil
        signInCode = nil
    }

    func clear() async throws {
        try await run { [self] client in
            calendarSync.willTurnOff(accounts.allOutOfOffice, isComplete: accounts.haveOutOfOffice, now: .now)
            let current = try await client.status(now: .now)
            guard current?.isBusy == true else {
                status = current
                return
            }
            try await clear(client)
        }
    }

    /// Ends with the event you are in. Outside of one, it has no end.
    func setBusy() async throws {
        try await run { [self] client in
            let current = try await client.status(now: .now)
            guard current?.isBusy != true else {
                status = current
                return
            }
            calendarSync.willTurnBackOn()
            guard let end = CalendarStatusSync.busyEnd(accounts.allOutOfOffice, now: .now) else {
                try await client.setBusy(until: nil)
                status = .busy(until: nil)
                return
            }
            try await setBusy(until: end, client)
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
            case .setBusy(let end):
                try await setBusy(until: end, client)
            case .clear:
                try await clear(client)
            case nil: break
            }
        }
    }

    private func checkCalendarsAndSync() async {
        await accounts.checkAll()
        await sync()
    }

    private func setBusy(until end: Date, _ client: GitHubClient) async throws {
        calendarSync.willSetBusy(until: end)
        try await client.setBusy(until: end)
        calendarSync.didSetBusy(until: end)
        status = .busy(until: end)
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
            guard isOn, let client else { return }
            defer { needsYouToSetBusy = calendarSync.needsYouToSetBusy(accounts.allOutOfOffice, now: .now) }
            do {
                try await work(client)
                isTokenRejected = false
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
