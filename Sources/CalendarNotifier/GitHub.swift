import Foundation
import NotifierCore

@MainActor
@Observable
final class GitHub {
    private(set) var status: GitHubStatus?
    /// The code to enter on GitHub while connecting.
    private(set) var signInCode: String?
    private(set) var problem: CheckProblem?
    /// The status is scoped to an organization that blocks the app. Stays set until a check works.
    private(set) var isStatusRestricted = false
    private(set) var recheckStatus: RecheckStatus?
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
    /// The progress of the check that a click on the warning starts.
    enum RecheckStatus { case checking, worked }

    private var needsYouToSetBusy = false
    private var isTokenRejected = false
    private var isRestrictionUnseen = false
    private var isRestrictionExplained = false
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

    /// From when the restriction starts until you dismiss its message.
    var hasUnseenRestriction: Bool { hasAccount && isRestrictionUnseen }

    /// The message in the menu. A click that runs into the restriction again brings it back, but not the dot.
    var explainsRestriction: Bool { hasAccount && !isTokenRejected && isRestrictionExplained }

    func dismissRestriction() {
        isRestrictionUnseen = false
        isRestrictionExplained = false
    }

    /// Where you can clear the status. Without the name, the home page has a menu for it.
    var profileURL: URL {
        let home = URL(string: "https://github.com")!
        return accountName.map { home.appending(path: $0) } ?? home
    }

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
        try? await followCalendar(isAutomatic: false)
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
            isStatusRestricted = false
            dismissRestriction()
            status = nil
            needsYouToSetBusy = false
            problem = nil
            lastChecked = nil
        } catch where task.isCancelled { return }
        updateLookups()
        await loadAccountName()
        await accounts.checkAll()
        try? await followCalendar(isAutomatic: false)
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
    }

    func sync() async { try? await followCalendar(isAutomatic: true) }

    /// For the warning, which may be out of date.
    func recheck() async throws {
        guard recheckStatus == nil else { return }
        recheckStatus = .checking
        defer { recheckStatus = nil }
        // Most checks are so quick that the spinner would only flash.
        async let minimumTime: Void = Task.sleep(for: .seconds(0.8))
        // Counts as automatic, so that the message waits for the spinner.
        do { try await followCalendar(isAutomatic: true) } catch {
            try? await minimumTime
            if case GitHubError.statusRestricted = error { isRestrictionExplained = true }
            throw error
        }
        try await minimumTime
        recheckStatus = .worked
        try await Task.sleep(for: .seconds(1.5))
    }

    private func followCalendar(isAutomatic: Bool) async throws {
        if let end = status?.end, end <= .now { status = nil }
        try await run(isAutomatic: isAutomatic) { [self] client in
            let current = try await readStatus(client)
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
    private func run(
        isAutomatic: Bool = false, _ work: @escaping @MainActor (GitHubClient) async throws -> Void
    ) async throws {
        let previous = lastWork
        let task = Task {
            _ = await previous?.result
            guard let client else { return }
            defer { needsYouToSetBusy = calendarSync.needsYouToSetBusy(accounts.allOutOfOffice, now: .now) }
            do {
                try await work(client)
                isTokenRejected = false
                isStatusRestricted = false
                dismissRestriction()
                problem = nil
                lastChecked = .now
            } catch GitHubError.statusRestricted {
                isTokenRejected = false
                // The app tries every minute, so later times only matter after a click.
                if !isStatusRestricted { isRestrictionUnseen = true }
                if !isStatusRestricted || !isAutomatic { isRestrictionExplained = true }
                isStatusRestricted = true
                problem = .failed
                throw GitHubError.statusRestricted
            } catch {
                if case GitHubError.tokenRejected = error {
                    isTokenRejected = true
                    problem = nil
                    status = nil
                } else {
                    problem = .failed
                    Log.failure("check or change the GitHub status", error)
                }
                throw error
            }
        }
        lastWork = task
        try await task.value
    }
}
