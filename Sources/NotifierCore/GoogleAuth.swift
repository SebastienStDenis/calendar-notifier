import CryptoKit
import Foundation

public enum AuthError: Error, LocalizedError {
    case signInExpired
    case incompleteResponse
    case denied
    case calendarNotAllowed

    public var errorDescription: String? {
        switch self {
        case .signInExpired: return "Sign in again"
        case .incompleteResponse: return "Google did not finish the sign-in. Try again."
        case .denied: return "Google did not allow access"
        case .calendarNotAllowed: return "Calendar access was not allowed. Sign in again and tick all the calendar boxes."
        }
    }
}

public struct SignInRequest: Sendable {
    let state = Self.randomToken()
    let verifier = Self.randomToken()
    let clientID: String
    static let calendarScopes: Set = [
        "https://www.googleapis.com/auth/calendar.events.readonly",
        "https://www.googleapis.com/auth/calendar.calendarlist.readonly",
    ]
    private static let directoryScope = "https://www.googleapis.com/auth/directory.readonly"

    public init(clientID: String) { self.clientID = clientID }

    /// Google only accepts the client ID in reverse. `Info.plist` has the same scheme.
    var redirectURI: String { clientID.split(separator: ".").reversed().joined(separator: ".") + ":/oauth2redirect" }

    public var url: URL {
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

    /// `nil` if the answer is for another sign-in.
    public func code(in callback: URL) throws -> String? {
        let query = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        guard value("state") == state else { return nil }
        guard let code = value("code") else { throw AuthError.denied }
        return code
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

    private let clientID: String
    private let transport: Transport

    public init(clientID: String, transport: @escaping Transport) {
        self.clientID = clientID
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
        } catch let error as HTTPError where ["invalid_grant", "unauthorized_client"].contains(where: error.body.contains) {
            throw AuthError.signInExpired
        }
    }

    private func token(_ parameters: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(formEncode(parameters.merging(["client_id": clientID]) { $1 }).utf8)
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
