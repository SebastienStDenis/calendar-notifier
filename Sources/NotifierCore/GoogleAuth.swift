import CryptoKit
import Foundation

public struct OAuthClient: Decodable, Sendable {
    public var clientID: String
    public var clientSecret: String

    private enum Root: String, CodingKey { case installed }
    private enum Keys: String, CodingKey { case clientID = "client_id", clientSecret = "client_secret" }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Root.self).nestedContainer(keyedBy: Keys.self, forKey: .installed)
        clientID = try values.decode(String.self, forKey: .clientID)
        clientSecret = try values.decode(String.self, forKey: .clientSecret)
    }
}

public enum AuthError: Error, LocalizedError {
    case signInExpired
    case incompleteResponse
    case calendarNotAllowed

    public var errorDescription: String? {
        switch self {
        case .signInExpired: return "Sign in again"
        case .incompleteResponse: return "Google did not finish the sign-in. Try again."
        case .calendarNotAllowed: return "Calendar access was not allowed. Sign in again and tick all the calendar boxes."
        }
    }
}

public struct SignInRequest: Sendable {
    public let state = Self.randomToken()
    let verifier = Self.randomToken()
    let redirectURI: String
    static let calendarScopes: Set = [
        "https://www.googleapis.com/auth/calendar.events.readonly",
        "https://www.googleapis.com/auth/calendar.calendarlist.readonly",
    ]
    private static let directoryScope = "https://www.googleapis.com/auth/directory.readonly"

    public init(port: UInt16) { redirectURI = "http://127.0.0.1:\(port)" }

    public func url(clientID: String) -> URL {
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        return URL(string: "https://accounts.google.com/o/oauth2/v2/auth?" + formEncode([
            "client_id": clientID,
            "redirect_uri": redirectURI,
            "response_type": "code",
            "scope": (["openid", "email", Self.directoryScope] + Self.calendarScopes.sorted()).joined(separator: " "),
            "code_challenge": challenge,
            "code_challenge_method": "S256",
            "state": state,
            "access_type": "offline",
            "prompt": "consent select_account",
        ]))!
    }

    private static func randomToken() -> String {
        Data((0..<32).map { _ in UInt8.random(in: .min ... .max) }).base64URL
    }
}

public struct GoogleAuth: Sendable {
    public struct AccessToken: Sendable {
        public var value: String
        public var expires: Date
    }

    private struct TokenResponse: Decodable {
        var access_token: String
        var expires_in: Double
        var refresh_token: String?
        var id_token: String?
        var scope: String?
    }

    public let client: OAuthClient
    private let transport: Transport

    public init(client: OAuthClient, transport: @escaping Transport) {
        self.client = client
        self.transport = transport
    }

    public func exchange(code: String, for request: SignInRequest) async throws -> (email: String, refreshToken: String) {
        let response = try await token([
            "grant_type": "authorization_code",
            "code": code,
            "code_verifier": request.verifier,
            "redirect_uri": request.redirectURI,
        ])
        let granted = Set((response.scope ?? "").components(separatedBy: " "))
        guard granted.isSuperset(of: SignInRequest.calendarScopes) else { throw AuthError.calendarNotAllowed }
        guard let refreshToken = response.refresh_token,
              let email = response.id_token.flatMap(Self.email(inIDToken:))
        else { throw AuthError.incompleteResponse }
        return (email, refreshToken)
    }

    public func refresh(_ refreshToken: String, now: Date) async throws -> AccessToken {
        do {
            let response = try await token(["grant_type": "refresh_token", "refresh_token": refreshToken])
            return AccessToken(value: response.access_token, expires: now.addingTimeInterval(response.expires_in - 120))
        } catch let error as HTTPError where error.body.contains("invalid_grant") {
            throw AuthError.signInExpired
        }
    }

    private func token(_ parameters: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let credentials = ["client_id": client.clientID, "client_secret": client.clientSecret]
        request.httpBody = Data(formEncode(parameters.merging(credentials) { $1 }).utf8)
        let (data, status) = try await transport(request)
        guard status == 200 else { throw HTTPError(status: status, body: String(decoding: data, as: UTF8.self)) }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    static func email(inIDToken token: String) -> String? {
        struct Claims: Decodable { var email: String? }
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var payload = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        return Data(base64Encoded: payload).flatMap { try? JSONDecoder().decode(Claims.self, from: $0).email }
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
