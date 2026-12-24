import Foundation
import Testing
@testable import NotifierCore

private actor FakeGitHub {
    var answers: [String?]
    var requests: [String] = []
    var waits: [Int] = []

    init(_ answers: [String?]) { self.answers = answers }

    /// A nil answer is a lost connection.
    func answer(_ request: URLRequest) throws -> (Data, Int) {
        requests.append("\(request.url!.path) \(String(decoding: request.httpBody ?? Data(), as: UTF8.self))")
        guard let answer = answers.removeFirst() else { throw URLError(.notConnectedToInternet) }
        return (Data(answer.utf8), 200)
    }

    func wait(_ seconds: Int) { waits.append(seconds) }
}

@Suite struct GitHubSignInTests {
    private let code = #"{"device_code": "device", "user_code": "ABCD-1234", "expires_in": 60, "interval": 5}"#
    private let pending = #"{"error": "authorization_pending"}"#

    private func signIn(_ gitHub: FakeGitHub) async throws -> String? {
        let signIn = GitHubSignIn(clientID: "client", transport: { try await gitHub.answer($0) })
        return try await signIn.token(for: signIn.requestCode()) { await gitHub.wait($0) }
    }

    @Test func waitsUntilYouEnterTheCode() async throws {
        let gitHub = FakeGitHub([code, pending, #"{"access_token": "token"}"#])
        #expect(try await signIn(gitHub) == "token")
        #expect(await gitHub.requests == [
            "/login/device/code client_id=client&scope=user",
        ] + Array(repeating: "/login/oauth/access_token client_id=client&device_code=device"
            + "&grant_type=\(percentEncode("urn:ietf:params:oauth:grant-type:device_code"))", count: 2))
    }

    @Test func slowsDownWhenAsked() async throws {
        let gitHub = FakeGitHub([code, #"{"error": "slow_down"}"#, pending, #"{"access_token": "token"}"#])
        #expect(try await signIn(gitHub) == "token")
        #expect(await gitHub.waits == [5, 10, 10])
    }

    @Test func keepsWaitingThroughOutages() async throws {
        #expect(try await signIn(FakeGitHub([code, nil, "<html>", #"{"access_token": "token"}"#])) == "token")
    }

    @Test(arguments: ["expired_token", "access_denied"])
    func endsQuietly(error: String) async throws {
        #expect(try await signIn(FakeGitHub([code, #"{"error": "\#(error)"}"#])) == nil)
    }

    @Test func stopsWhenTheCodeRunsOut() async throws {
        let gitHub = FakeGitHub([code] + Array(repeating: nil, count: 12))
        #expect(try await signIn(gitHub) == nil)
        #expect(await gitHub.waits.count == 12)
    }

    @Test(arguments: [0, 1])
    func reportsOtherProblems(codesFirst: Int) async {
        let failure = #"{"error": "device_flow_disabled", "error_description": "Device Flow is off"}"#
        await #expect(throws: GitHubError.self) {
            try await signIn(FakeGitHub(Array(repeating: code, count: codesFirst) + [failure]))
        }
    }
}
