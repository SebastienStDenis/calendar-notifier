import Foundation
import Network

enum SignInError: Error, LocalizedError {
    case cancelled
    case denied

    var errorDescription: String? {
        switch self {
        case .cancelled: return "Sign-in was cancelled"
        case .denied: return "Google did not allow access"
        }
    }
}

/// Receives the browser redirect that ends a Google sign-in.
@MainActor
final class SignInServer {
    private let listener: NWListener
    private var portContinuation: CheckedContinuation<UInt16, Error>?
    private var codeContinuation: CheckedContinuation<String, Error>?
    private var expectedState = ""
    private var isCancelled = false

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
    }

    func start() async throws -> UInt16 {
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.receive(on: connection) }
        }
        listener.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated { self?.listenerChanged(to: state) }
        }
        return try await withCheckedThrowingContinuation { continuation in
            portContinuation = continuation
            listener.start(queue: .main)
        }
    }

    func waitForCode(state: String) async throws -> String {
        if isCancelled { throw SignInError.cancelled }
        expectedState = state
        return try await withCheckedThrowingContinuation { codeContinuation = $0 }
    }

    func cancel() {
        isCancelled = true
        finish(.failure(SignInError.cancelled))
    }

    private func listenerChanged(to state: NWListener.State) {
        switch state {
        case .ready: portContinuation?.resume(returning: listener.port?.rawValue ?? 0)
        case .failed(let error): portContinuation?.resume(throwing: error)
        case .cancelled: portContinuation?.resume(throwing: SignInError.cancelled)
        default: return
        }
        portContinuation = nil
    }

    private func receive(on connection: NWConnection) {
        connection.start(queue: .main)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            MainActor.assumeIsolated {
                self?.handle(String(decoding: data ?? Data(), as: UTF8.self), on: connection)
            }
        }
    }

    private func handle(_ request: String, on connection: NWConnection) {
        let target = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
        let query = URLComponents(string: target)?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }

        guard codeContinuation != nil, value("state") == expectedState else {
            return reply("404 Not Found", "Page not found.", on: connection)
        }
        if let code = value("code") {
            reply("200 OK", "You can close this tab and go back to Calendar Notifier.", on: connection)
            finish(.success(code))
        } else {
            reply("200 OK", "Sign-in did not finish. You can close this tab.", on: connection)
            finish(.failure(SignInError.denied))
        }
    }

    private func reply(_ status: String, _ text: String, on connection: NWConnection) {
        let response = "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\n"
            + "Content-Length: \(text.utf8.count)\r\nConnection: close\r\n\r\n\(text)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }

    private func finish(_ result: Result<String, Error>) {
        codeContinuation?.resume(with: result)
        codeContinuation = nil
        listener.cancel()
    }
}
