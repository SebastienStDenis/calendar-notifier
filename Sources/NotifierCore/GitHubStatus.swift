import Foundation

public struct GitHubStatus: Equatable, Sendable {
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

    public static func busy(until end: Date?) -> GitHubStatus {
        GitHubStatus(emoji: "🚪", message: "", isBusy: true, end: end)
    }
}

public enum GitHubError: Error, LocalizedError {
    case tokenRejected
    /// The status is only shown to an organization that doesn't let the app in.
    case statusRestricted
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .tokenRejected: return "GitHub did not accept the sign-in. Sign in to GitHub again."
        case .statusRestricted:
            return "Your current GitHub status is scoped to an organization that the app can't access. "
                + "Clear it on GitHub so the app can read and update it."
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
            var emojiHTML: String?
            var message: String?
            var indicatesLimitedAvailability: Bool
            var expiresAt: String?
        }
        struct Viewer: Decodable {
            var login: String?
            var status: Status?
        }
        struct Result: Decodable { var viewer: Viewer? }
        var data: Result?
        var errors: [Failure]?
    }

    private struct Body: Encodable {
        var query: String
        var variables: [String: String?]
    }

    private let token: String
    private let transport: Transport

    public init(token: String, transport: @escaping Transport) {
        self.token = token
        self.transport = transport
    }

    public func accountName() async throws -> String? {
        try await send("query { viewer { login } }")?.viewer?.login
    }

    public func status(now: Date) async throws -> GitHubStatus? {
        let result = try await send(
            "query { viewer { status { emojiHTML message indicatesLimitedAvailability expiresAt } } }")
        guard let status = result?.viewer?.status else { return nil }
        let end = status.expiresAt.flatMap { ISO8601DateFormatter().date(from: $0) }
        if let end, end <= now { return nil }
        let emoji = (status.emojiHTML ?? "")
            .replacing(/<[^>]*>/, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        return GitHubStatus(
            emoji: emoji, message: status.message ?? "", isBusy: status.indicatesLimitedAvailability, end: end)
    }

    public func setBusy(until end: Date?) async throws {
        let variables = ["emoji": ":door:", "end": end.map { ISO8601DateFormatter().string(from: $0) }]
        try await send("""
            mutation($emoji: String, $end: DateTime) {
              changeUserStatus(input: {emoji: $emoji, message: "", limitedAvailability: true, expiresAt: $end}) {
                clientMutationId
              }
            }
            """, variables: variables)
    }

    public func clear() async throws {
        try await send("mutation { changeUserStatus(input: {limitedAvailability: false}) { clientMutationId } }")
    }

    @discardableResult
    private func send(_ query: String, variables: [String: String?] = [:]) async throws -> Response.Result? {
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
            if failure.type == "INSUFFICIENT_SCOPES" { throw GitHubError.tokenRejected }
            // The type is the same as for other refusals, so only the message tells.
            if failure.message.contains("OAuth App access restrictions") { throw GitHubError.statusRestricted }
            throw GitHubError.failed(failure.message)
        }
        return response.data
    }
}
