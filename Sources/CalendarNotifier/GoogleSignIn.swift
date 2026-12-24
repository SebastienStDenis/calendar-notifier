import AppKit
import NotifierCore

enum SignInError: Error {
    case cancelled
}

/// Opens Google's sign-in page in the browser, which then opens the app again with the answer.
@MainActor
final class GoogleSignIn {
    let request: SignInRequest
    private var continuation: CheckedContinuation<String, Error>?

    init(clientID: String) { request = SignInRequest(clientID: clientID) }

    func code() async throws -> String {
        NSWorkspace.shared.open(request.url)
        return try await withCheckedThrowingContinuation { continuation = $0 }
    }

    func receive(_ url: URL) {
        do {
            guard let code = try request.code(in: url) else { return }
            finish(.success(code))
        } catch {
            finish(.failure(error))
        }
    }

    func cancel() { finish(.failure(SignInError.cancelled)) }

    private func finish(_ result: Result<String, Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }
}
