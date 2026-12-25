import Foundation
import Testing
@testable import NotifierCore

@Suite struct ReleaseTests {
    private func latest(_ answer: String, status: Int = 200) async throws -> Release? {
        try await Release.latest(in: "me/app") { request in
            #expect(request.url?.absoluteString == "https://api.github.com/repos/me/app/releases/latest")
            return (Data(answer.utf8), status)
        }
    }

    @Test func readsTheLatestRelease() async throws {
        let release = try await latest("""
            {"tag_name": "v1.2", "assets": [
                {"browser_download_url": "https://github.com/notes.txt"}, {"browser_download_url": "https://github.com/app.zip"}
            ]}
            """)
        #expect(release == Release(version: "1.2", download: URL(string: "https://github.com/app.zip")!))
    }

    @Test func ignoresReleasesWithoutAnApp() async throws {
        #expect(try await latest(#"{"tag_name": "v1.2", "assets": []}"#) == nil)
    }

    @Test func failsWhenThereIsNoRelease() async {
        await #expect(throws: GitHubError.self) { try await latest(#"{"message": "Not Found"}"#, status: 404) }
    }

    @Test(arguments: [("1.2", "1.1", true), ("1.10", "1.9", true), ("2.0", "1.9", true), ("1.1", "1.1", false), ("1.1", "1.2", false)])
    func comparesVersions(release: String, installed: String, isNewer: Bool) {
        let release = Release(version: release, download: URL(string: "https://github.com/app.zip")!)
        #expect(release.isNewer(than: installed) == isNewer)
    }
}
