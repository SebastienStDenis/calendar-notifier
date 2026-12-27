import AppKit
import NotifierCore

struct UpdateError: Error {}

@MainActor
@Observable
final class Updates {
    private(set) var available: Release?
    private(set) var installStatus: InstallStatus?
    private(set) var checkStatus: CheckStatus?
    /// The version to announce after an update, for as long as the announcement shows.
    private(set) var announcedVersion: String?
    private var skippedVersion = UserDefaults.standard.string(forKey: "skippedVersion")

    /// The progress of a check that you asked for. The hourly check does not show any.
    enum CheckStatus: Equatable {
        case checking
        case upToDate(version: String)
    }

    enum InstallStatus: String {
        case updating = "Updating"
        case restarting = "Restarting"
    }

    private static let updatedVersionKey = "updatedVersion"
    private static let repository = "SebastienStDenis/calendar-notifier"

    /// There is an update that you did not skip.
    var isUnseen: Bool { available != nil && available?.version != skippedVersion }

    private static var installedVersion: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    /// Shows once after each update. Stops early when the task is cancelled.
    func announceUpdate() async {
        guard let version = UserDefaults.standard.string(forKey: Self.updatedVersionKey), version == Self.installedVersion,
              // Lets the window open first, so that the fade is visible.
              (try? await Task.sleep(for: .seconds(0.3))) != nil else { return }
        UserDefaults.standard.removeObject(forKey: Self.updatedVersionKey)
        announcedVersion = version
        try? await Task.sleep(for: .seconds(3))
        announcedVersion = nil
    }

    func check() async throws {
        guard let installed = Self.installedVersion,
              let latest = try await Release.latest(in: Self.repository, transport: Accounts.transport) else { throw UpdateError() }
        available = latest.isNewer(than: installed) ? latest : nil
    }

    /// Also shows an update that you skipped, because you asked for it.
    func checkNow() async throws {
        guard checkStatus == nil else { return }
        checkStatus = .checking
        defer { checkStatus = nil }
        // Most checks are so quick that the spinner would only flash.
        async let minimumTime: Void = Task.sleep(for: .seconds(0.8))
        try await check()
        try await minimumTime
        if available != nil {
            setSkippedVersion(nil)
        } else if let version = Self.installedVersion {
            checkStatus = .upToDate(version: version)
            try await Task.sleep(for: .seconds(2))
        }
    }

    func skip() {
        setSkippedVersion(available?.version)
    }

    private func setSkippedVersion(_ version: String?) {
        skippedVersion = version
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
