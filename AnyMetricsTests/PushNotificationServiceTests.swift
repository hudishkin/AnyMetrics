import XCTest
@testable import AnyMetrics

@MainActor
final class PushNotificationServiceTests: XCTestCase {

    private var transport: ScriptedTransport!
    private var tokens: MemorySessionStore!
    private var defaults: UserDefaults!
    private var defaultsName: String!
    private var invalidated = false
    private var push: PushNotificationService!

    override func setUp() {
        let transport = ScriptedTransport()
        self.transport = transport
        tokens = MemorySessionStore()
        let (servers, defaults, name) = makeServerStore()
        self.defaults = defaults
        defaultsName = name
        defaults.set(String(repeating: "ab", count: 32), forKey: "push.deviceToken")
        invalidated = false
        push = PushNotificationService(
            defaults: defaults,
            servers: servers,
            tokens: tokens,
            transport: { request in
                try await transport.send(request)
            },
            invalidateSession: { [weak self] serverID in
                self?.invalidated = true
                self?.tokens.sessions[serverID] = nil
            }
        )
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: defaultsName)
    }

    func testSyncWithSessionSendsBearerAndReturnsLinkedUser() async {
        tokens.sessions["local"] = StoredSession(token: "session-token", userID: apiUserID)
        transport.responses = [
            .success((200, apiJSON(#"{"registered":true,"userId":"6f1e5c3a-1b7d-4e2a-9c0d-8a4b2f6e1d30"}"#)))
        ]

        let result = await push.syncWithServer()

        XCTAssertEqual(result, .registered(userId: apiUserID))
        XCTAssertFalse(invalidated)
        guard let request = transport.requests.first else {
            return XCTFail("Expected a request")
        }
        XCTAssertEqual(request.httpMethod, "PUT")
        XCTAssertEqual(request.url?.path, "/v1/push/devices")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer session-token")
        let body = apiObject(request.httpBody)
        XCTAssertEqual(body["token"] as? String, String(repeating: "ab", count: 32))
        XCTAssertEqual(body["sandbox"] as? Bool, true)
        XCTAssertEqual(body["platform"] as? String, "ios")
    }

    func testSyncWithoutSessionOmitsAuthorization() async {
        transport.responses = [
            .success((200, apiJSON(#"{"registered":true,"userId":null}"#)))
        ]

        let result = await push.syncWithServer()

        XCTAssertEqual(result, .registered(userId: nil))
        XCTAssertFalse(invalidated)
        guard let request = transport.requests.first else {
            return XCTFail("Expected a request")
        }
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
    }

    func testSyncWithDeadBearerDropsSessionAndRetriesAsGuest() async {
        tokens.sessions["local"] = StoredSession(token: "dead-token", userID: apiUserID)
        transport.responses = [
            .success((401, apiJSON(#"{"error":{"code":"UNAUTHORIZED","message":"A session token is required."}}"#))),
            .success((200, apiJSON(#"{"registered":true,"userId":null}"#)))
        ]

        let result = await push.syncWithServer()

        XCTAssertEqual(result, .registered(userId: nil))
        XCTAssertTrue(invalidated)
        XCTAssertTrue(tokens.sessions.isEmpty)
        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertEqual(
            transport.requests[0].value(forHTTPHeaderField: "Authorization"),
            "Bearer dead-token"
        )
        XCTAssertNil(transport.requests[1].value(forHTTPHeaderField: "Authorization"))
    }

    func testUnlinkDeletesTheTokenThenRegistersAsGuest() async {
        transport.responses = [
            .success((204, Data())),
            .success((200, apiJSON(#"{"registered":true,"userId":null}"#)))
        ]

        await push.unlinkFromAccount()

        XCTAssertEqual(transport.requests.map(\.httpMethod), ["DELETE", "PUT"])
        XCTAssertNil(transport.requests[0].value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(transport.requests[1].value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(
            apiObject(transport.requests[0].httpBody)["token"] as? String,
            String(repeating: "ab", count: 32)
        )
    }

    func testSyncWithSessionKeepsNonUnauthorizedFailures() async {
        tokens.sessions["local"] = StoredSession(token: "session-token", userID: apiUserID)
        transport.responses = [
            .success((429, apiJSON(#"{"error":{"code":"RATE_LIMITED","message":"Too many push registration requests."}}"#)))
        ]

        let result = await push.syncWithServer()

        if case .failed(let message) = result {
            XCTAssertFalse(message.isEmpty)
        } else {
            XCTFail("Expected failure, got \(result)")
        }
        XCTAssertFalse(invalidated)
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertEqual(
            transport.requests[0].value(forHTTPHeaderField: "Authorization"),
            "Bearer session-token"
        )
    }
}
