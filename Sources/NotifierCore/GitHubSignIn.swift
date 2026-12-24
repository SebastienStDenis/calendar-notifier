import Foundation

/// Signs in with a short code that you enter on GitHub, so the app needs no secret of its own.
public struct GitHubSignIn: Sendable {
    public struct Code: Decodable, Sendable {
        public var user_code: String
        var device_code: String
        var expires_in: Int
        var interval: Int
    }

    private struct TokenResponse: Decodable { var access_token: String }

    private struct Failure: Decodable {
        var error: String
        var error_description: String?
    }

    private let clientID: String
    private let transport: Transport

    public init(clientID: String, transport: @escaping Transport) {
        self.clientID = clientID
        self.transport = transport
    }

    public func requestCode() async throws -> Code {
        let data = try await post("device/code", ["scope": "user"])
        if let code = try? JSONDecoder().decode(Code.self, from: data) { return code }
        throw Self.error(in: data)
    }

    /// Nil when the code expired or you refused access.
    public func token(
        for code: Code, sleep: @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    ) async throws -> String? {
        var interval = code.interval
        var waited = 0
        while waited < code.expires_in {
            try await sleep(interval)
            waited += interval
            // A lost connection should not end the sign-in while the code still works.
            guard let data = try? await post("oauth/access_token", [
                "device_code": code.device_code,
                "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
            ]) else { continue }
            if let response = try? JSONDecoder().decode(TokenResponse.self, from: data) { return response.access_token }
            guard let failure = try? JSONDecoder().decode(Failure.self, from: data) else { continue }
            switch failure.error {
            case "authorization_pending": break
            case "slow_down": interval += 5
            case "expired_token", "access_denied": return nil
            default: throw Self.error(in: data)
            }
        }
        return nil
    }

    private func post(_ path: String, _ parameters: [String: String]) async throws -> Data {
        var request = URLRequest(url: URL(string: "https://github.com/login/\(path)")!, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(formEncode(parameters.merging(["client_id": clientID]) { $1 }).utf8)
        return try await transport(request).0
    }

    private static func error(in data: Data) -> GitHubError {
        let failure = try? JSONDecoder().decode(Failure.self, from: data)
        return .failed(failure?.error_description ?? failure?.error ?? "no sign-in code")
    }
}
