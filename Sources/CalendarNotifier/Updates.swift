import AppKit
import NotifierCore

struct UpdateError: Error {}

@MainActor
@Observable
final class Updates {
    /// What a check can change.
    private struct Checked {
        var available: Release?
        var skippedVersion = UserDefaults.standard.string(forKey: "skippedVersion")
    }

    private var results = Results(Checked())
    private(set) var installStatus: InstallStatus?
    /// Only for a check that you asked for. The hourly check does not show anything.
    private(set) var isChecking = false
    /// Set for as long as it shows.
    private(set) var announcement: Announcement?

    enum Announcement: Equatable {
        case upToDate(version: String)
        case updated(version: String)

        var text: String {
            switch self {
            case .upToDate(let version): "Up to date (\(version))"
            case .updated(let version): "Updated to \(version)"
            }
        }
    }

    enum InstallStatus: String {
        case updating = "Updating"
        case restarting = "Restarting"
    }

    private static let updatedVersionKey = "updatedVersion"
    private static let repository = "SebastienStDenis/calendar-notifier"

    func holdResults() { results.hold() }

    func releaseResults() { results.release() }

    var available: Release? { results.shown.available }

    /// There is an update that you did not skip.
    var isUnseen: Bool { available != nil && available?.version != results.shown.skippedVersion }

    private static var installedVersion: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    /// Shows once after each update. Stops early when the task is cancelled.
    func announceUpdate() async {
        guard let version = UserDefaults.standard.string(forKey: Self.updatedVersionKey), version == Self.installedVersion,
              // Lets the window open first, so that the fade is visible.
              (try? await Task.sleep(for: .seconds(0.3))) != nil else { return }
        UserDefaults.standard.removeObject(forKey: Self.updatedVersionKey)
        await announce(.updated(version: version), for: 3)
    }

    /// Does nothing if the check found an update.
    func announceUpToDate() async {
        guard results.latest.available == nil, let version = Self.installedVersion else { return }
        await announce(.upToDate(version: version), for: 2)
    }

    private func announce(_ announcement: Announcement, for seconds: Double) async {
        self.announcement = announcement
        try? await Task.sleep(for: .seconds(seconds))
        if self.announcement == announcement { self.announcement = nil }
    }

    func check() async throws {
        guard let installed = Self.installedVersion,
              let latest = try await Release.latest(in: Self.repository, transport: Accounts.transport) else { throw UpdateError() }
        results.latest.available = latest.isNewer(than: installed) ? latest : nil
    }

    /// Also shows an update that you skipped, because you asked for it.
    func checkNow() async throws {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        try await check()
        if results.latest.available != nil { setSkippedVersion(nil) }
    }

    func skip() {
        setSkippedVersion(available?.version)
        results.release()
    }

    private func setSkippedVersion(_ version: String?) {
        results.latest.skippedVersion = version
        UserDefaults.standard.set(version, forKey: "skippedVersion")
    }

    func install() async throws {
        guard let available, installStatus == nil else { return }
        installStatus = .updating
        defer { installStatus = nil }

        let installed = Bundle.main.bundleURL
        let folder = try FileManager.default.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: installed, create: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let (archive, response) = try await URLSession.shared.download(from: available.download)
        defer { try? FileManager.default.removeItem(at: archive) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError() }
        try await run("/usr/bin/ditto", "-x", "-k", archive.path, folder.path)
        let update = folder.appending(path: "Calendar Notifier.app")
        try await run("/usr/bin/codesign", "--verify", "--deep", "--strict", update.path)
        _ = try FileManager.default.replaceItemAt(installed, withItemAt: update, options: .usingNewMetadataOnly)
        installStatus = .restarting
        // Leaves time to read why the app is about to disappear.
        try await Task.sleep(for: .seconds(1.5))
        UserDefaults.standard.set(available.version, forKey: Self.updatedVersionKey)
        try relaunch(installed)
    }

    /// Waits for this copy to quit, so that two copies never check the calendars at once.
    /// Without -n, macOS sometimes tries to show the copy that just quit instead of opening the new one.
    private func relaunch(_ app: URL) throws {
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = [
            "-c", #"while kill -0 "$0" 2>/dev/null; do sleep 0.2; done; open -n "$1""#,
            String(ProcessInfo.processInfo.processIdentifier), app.path,
        ]
        try shell.run()
        NSApplication.shared.terminate(nil)
    }

    private func run(_ tool: String, _ arguments: String...) async throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        let status = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch { continuation.resume(throwing: error) }
        }
        guard status == 0 else { throw UpdateError() }
    }
}
