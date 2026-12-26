import Foundation

public struct Release: Equatable, Sendable {
    public let version: String
    public let download: URL
    public init(version: String, download: URL) { self.version = version; self.download = download }

    private struct Response: Decodable {
        struct Asset: Decodable { var browser_download_url: URL }
        var tag_name: String
        var assets: [Asset]
    }

    /// Nil when the release has no app to download.
    public static func latest(in repository: String, transport: Transport) async throws -> Release? {
        let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
        let (data, status) = try await transport(URLRequest(url: url, timeoutInterval: 10))
        guard status == 200 else { throw GitHubError.failed("error \(status)") }
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard let asset = response.assets.first(where: { $0.browser_download_url.pathExtension == "zip" }) else { return nil }
        return Release(version: String(response.tag_name.trimmingPrefix("v")), download: asset.browser_download_url)
    }

    public func isNewer(than version: String) -> Bool {
        self.version.compare(version, options: .numeric) == .orderedDescending
    }
}
