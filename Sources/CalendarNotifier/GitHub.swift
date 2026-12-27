import Foundation
import NotifierCore

@MainActor
@Observable
final class GitHub {
    private(set) var status: GitHubStatus?
    /// The code to enter on GitHub while connecting.
    private(set) var signInCode: String?
    private(set) var problem: String?
    /// Why the last check or change failed, unless you need to sign in again. The status may be out of date.
    private(set) var accessProblem: String?
    private(set) var lastChecked: Date?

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
    /// The app could not set or clear busy by itself.
    private var isChangeBlocked = false
    private var isBlockUnseen = false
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

    var hasAccount: Bool { client != nil }

    var needsSignIn: Bool { hasAccount && isTokenRejected }

    /// Until you open the menu, which shows the problem.
    var hasUnseenBlock: Bool { hasAccount && isBlockUnseen }

    func markBlockSeen() { isBlockUnseen = false }

    var isRequestingCode: Bool { signInTask != nil && signInCode == nil }

    var isBusy: Bool { hasAccount && status?.isBusy == true }

    var isNotBusy: Bool { hasAccount && !isTokenRejected && !isBusy }

    /// You are out of office, but the app won't set busy by itself.
    var offersBusy: Bool { isNotBusy && needsYouToSetBusy }

    var isSyncOn: Bool { calendarSync.isOn }

    /// Waits for the calendars, which tell when it should end.
    var canSetBusy: Bool { accounts.haveOutOfOffice }

    func toggleSync() async {
        calendarSync.isOn.toggle()
        await sync()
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
            if !hasAccount { calendarSync.isOn = true }
            client = GitHubClient(token: token, transport: Accounts.transport)
            isTokenRejected = false
            isChangeBlocked = false
            isBlockUnseen = false
            status = nil
            needsYouToSetBusy = false
            problem = nil
            accessProblem = nil
            lastChecked = nil
        } catch where task.isCancelled { return }
        updateLookups()
        await loadAccountName()
        await accounts.checkAll()
        do { try await followCalendar() } catch GitHubError.statusRestricted {
            markBlockSeen()
            showAccessProblem()
        } catch {}
    }

    func showAccessProblem() {
        guard let accessProblem else { return }
        showAlert("Calendar Notifier could not access your GitHub status", accessProblem)
    }

    func loadAccountName() async {
        guard let name = try? await client?.accountName(), client != nil else { return }
        accountName = name
    }

    func disconnect() {
        Storage.removeGitHubToken()
        UserDefaults.standard.removeObject(forKey: "gitHubAccountName")
        client = nil
        updateLookups()
        cancelConnecting()
    }

    func cancelConnecting() {
        signInTask?.cancel()
        signInTask = nil
        signInCode = nil
    }

    func clear() async throws {
        try await run { [self] client in
            calendarSync.willTurnOff(accounts.allOutOfOffice, isComplete: accounts.haveOutOfOffice, now: .now)
            guard try await readStatus(client)?.isBusy == true else { return }
            try await clear(client)
        }
    }

    /// Ends with the event you are in. Outside of one, it has no end.
    func setBusy() async throws {
        do {
            try await run { [self] client in
                guard try await readStatus(client)?.isBusy != true else { return }
                // Without the account the events are gone too, and busy would have no end.
                guard hasAccount else { return }
                calendarSync.willTurnBackOn()
                guard let end = CalendarStatusSync.busyEnd(accounts.allOutOfOffice, now: .now) else {
                    try await client.setBusy(until: nil)
                    status = .busy(until: nil)
                    return
                }
                try await setBusy(until: end, client)
            }
        } catch GitHubError.statusRestricted {
            // The popup for your click has told you.
            isChangeBlocked = true
            throw GitHubError.statusRestricted
        }
    }

    func sync() async { try? await followCalendar() }

    private func followCalendar() async throws {
        if let end = status?.end, end <= .now { status = nil }
        try await run { [self] client in
            var isClearing = false
            do {
                let current = try await readStatus(client)
                let step = calendarSync.nextStep(
                    status: current, events: accounts.allOutOfOffice, isComplete: accounts.haveOutOfOffice, now: .now)
                switch step {
                case .setBusy(let end):
                    try await setBusy(until: end, client)
                case .clear:
                    isClearing = true
                    try await clear(client)
                case nil: break
                }
            } catch GitHubError.statusRestricted {
                // Even reading the status is refused, which only matters when there is something to change.
                let needsChange = isClearing || calendarSync.wantsBusy(accounts.allOutOfOffice, now: .now)
                // It is tried again every minute, so only the first time counts as unseen.
                isBlockUnseen = needsChange && (isBlockUnseen || !isChangeBlocked)
                isChangeBlocked = needsChange
                throw GitHubError.statusRestricted
            }
        }
    }

    /// Shows you as not busy when the status can't be read.
    private func readStatus(_ client: GitHubClient) async throws -> GitHubStatus? {
        do { status = try await client.status(now: .now) } catch {
            status = nil
            throw error
        }
        return status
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

    private func updateLookups() { accounts.readsOutOfOffice = hasAccount }

    /// One at a time, so that a check never undoes what you just clicked.
    private func run(_ work: @escaping @MainActor (GitHubClient) async throws -> Void) async throws {
        let previous = lastWork
        let task = Task {
            _ = await previous?.result
            guard let client else { return }
            defer { needsYouToSetBusy = calendarSync.needsYouToSetBusy(accounts.allOutOfOffice, now: .now) }
            do {
                try await work(client)
                isTokenRejected = false
                isChangeBlocked = false
                isBlockUnseen = false
                problem = nil
                accessProblem = nil
                lastChecked = .now
            } catch GitHubError.statusRestricted {
                isTokenRejected = false
                // Only popups explain this one.
                problem = nil
                accessProblem = GitHubError.statusRestricted.localizedDescription
                throw GitHubError.statusRestricted
            } catch {
                if case GitHubError.tokenRejected = error {
                    isTokenRejected = true
                    problem = nil
                    accessProblem = nil
                    status = nil
                } else {
                    problem = error.localizedDescription
                    accessProblem = problem
                }
                throw error
            }
        }
        lastWork = task
        try await task.value
    }
}
