import AppKit
import NotifierCore

struct UpdateError: Error, LocalizedError {
    var errorDescription: String? { "The download did not work. You still have your current version, so you can try again." }
}

@MainActor
@Observable
final class Updates {
    private(set) var available: Release?
    private(set) var isInstalling = false
    private var skippedVersion = UserDefaults.standard.string(forKey: "skippedVersion")

    private static let repository = "SebastienStDenis/calendar-notifier"

    /// There is an update that you did not skip.
    var isUnseen: Bool { available != nil && available?.version != skippedVersion }

    func check() async {
        guard let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let latest = try? await Release.latest(in: Self.repository, transport: Accounts.transport) else { return }
        available = latest.isNewer(than: installed) ? latest : nil
    }

    func skip() {
        skippedVersion = available?.version
        UserDefaults.standard.set(skippedVersion, forKey: "skippedVersion")
    }

    func install() async throws {
        guard let available, !isInstalling else { return }
        isInstalling = true
        defer { isInstalling = false }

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
        try relaunch(installed)
    }

    /// Waits for this copy to quit, so that two copies never check the calendars at once.
    private func relaunch(_ app: URL) throws {
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = [
            "-c", #"while kill -0 "$0" 2>/dev/null; do sleep 0.2; done; open "$1""#,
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
