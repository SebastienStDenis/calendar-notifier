import Foundation

public struct GitHubStatus: Codable, Equatable, Sendable {
    public var emoji: String
    public var message: String
    public var isBusy: Bool
    /// Nil when it has no end.
    public var end: Date?

    public init(emoji: String, message: String, isBusy: Bool, end: Date?) {
        self.emoji = emoji
        self.message = message
        self.isBusy = isBusy
        self.end = end
    }

    public static func away(until end: Date?) -> GitHubStatus {
        GitHubStatus(emoji: "🚪", message: "Away", isBusy: true, end: end)
    }
}

public enum GitHubError: Error, LocalizedError {
    case tokenRejected
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .tokenRejected: return "GitHub did not accept the token. It needs the \"user\" permission."
        case .failed(let reason): return "GitHub had a problem: \(reason)"
        }
    }
}

public struct GitHubClient: Sendable {
    private struct Response: Decodable {
        struct Failure: Decodable {
            var type: String?
            var message: String
        }
        struct Status: Decodable {
            var emoji: String?
            var emojiHTML: String?
            var message: String?
            var indicatesLimitedAvailability: Bool
            var expiresAt: String?
        }
        struct Viewer: Decodable { var status: Status? }
        struct Result: Decodable { var viewer: Viewer? }
        var data: Result?
        var errors: [Failure]?
    }

    private struct Body: Encodable {
        var query: String
        var variables: [String: String]
    }

    private let token: String
    private let transport: Transport

    public init(token: String, transport: @escaping Transport) {
        self.token = token
        self.transport = transport
    }

    public func status(now: Date) async throws -> GitHubStatus? {
        let result = try await send(
            "query { viewer { status { emoji emojiHTML message indicatesLimitedAvailability expiresAt } } }")
        guard let status = result?.viewer?.status else { return nil }
        let end = status.expiresAt.flatMap { ISO8601DateFormatter().date(from: $0) }
        if let end, end <= now { return nil }
        let character = (status.emojiHTML ?? "")
            .replacing(/<[^>]*>/, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        // GitHub's own emoji, such as :octocat:, are images.
        let emoji = character.isEmpty ? status.emoji ?? "" : character
        let message = status.message ?? ""
        if emoji.isEmpty, message.isEmpty, !status.indicatesLimitedAvailability { return nil }
        return GitHubStatus(emoji: emoji, message: message, isBusy: status.indicatesLimitedAvailability, end: end)
    }

    public func setAway(until end: Date?) async throws {
        let away = GitHubStatus.away(until: end)
        var variables = ["emoji": away.emoji, "message": away.message]
        variables["end"] = end.map { ISO8601DateFormatter().string(from: $0) }
        try await send("""
            mutation($emoji: String, $message: String, $end: DateTime) {
              changeUserStatus(input: {emoji: $emoji, message: $message, limitedAvailability: true, expiresAt: $end}) {
                clientMutationId
              }
            }
            """, variables: variables)
    }

    public func clear() async throws {
        try await send("mutation { changeUserStatus(input: {limitedAvailability: false}) { clientMutationId } }")
    }

    @discardableResult
    private func send(_ query: String, variables: [String: String] = [:]) async throws -> Response.Result? {
        var request = URLRequest(url: URL(string: "https://api.github.com/graphql")!, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(query: query, variables: variables))
        let (data, status) = try await transport(request)
        if status == 401 { throw GitHubError.tokenRejected }
        guard status == 200 else { throw GitHubError.failed("error \(status)") }
        let response = try JSONDecoder().decode(Response.self, from: data)
        if let failure = response.errors?.first {
            throw failure.type == "INSUFFICIENT_SCOPES" ? GitHubError.tokenRejected : .failed(failure.message)
        }
        return response.data
    }
}
