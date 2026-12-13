import Foundation
import XCTest
@testable import AnyMetrics

final class ScriptedTransport: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [URLRequest] = []
    private var queued: [Result<(Int, Data), Error>] = []

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    var responses: [Result<(Int, Data), Error>] {
        get {
            lock.lock()
            defer { lock.unlock() }
            return queued
        }
        set {
            lock.lock()
            queued = newValue
            lock.unlock()
        }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let next: Result<(Int, Data), Error> = {
            lock.lock()
            defer { lock.unlock() }
            recorded.append(request)
            guard !queued.isEmpty else {
                return .failure(URLError(.badServerResponse))
            }
            return queued.removeFirst()
        }()
        let (status, data) = try next.get()
        guard let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: nil,
            headerFields: nil
        ) else {
            throw URLError(.badServerResponse)
        }
        return (data, response)
    }
}

func apiJSON(_ value: String) -> Data {
    Data(value.utf8)
}

func apiObject(_ data: Data?) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: data ?? Data())) as? [String: Any] ?? [:]
}

let apiUserID = UUID(uuidString: "6f1e5c3a-1b7d-4e2a-9c0d-8a4b2f6e1d30")!
let apiJobID = UUID(uuidString: "80d9fc21-3e2d-41b6-93ec-0d5474cb0758")!

let apiSubscriptionNoneJSON = """
{"status":"none","provider":null,"productId":null,"currentPeriodEnd":null,"graceEndsAt":null,"autoRenewing":null,"pro":false}
"""

let apiSessionJSON = """
{"token":"opaque-session-token","user":{"id":"6f1e5c3a-1b7d-4e2a-9c0d-8a4b2f6e1d30","email":"ada@privaterelay.appleid.com","name":"Ada"},"balance":0,"paid":false,"subscription":\(apiSubscriptionNoneJSON)}
"""

let apiAccountJSON = """
{"user":{"id":"6f1e5c3a-1b7d-4e2a-9c0d-8a4b2f6e1d30","email":null,"name":null},"balance":2,"paid":true,"subscription":\(apiSubscriptionNoneJSON)}
"""

final class MemorySessionStore: SessionTokenStoring {
    var sessions: [String: StoredSession] = [:]

    func load(serverID: String) -> StoredSession? {
        sessions[serverID]
    }

    func save(_ session: StoredSession?, serverID: String) throws {
        sessions[serverID] = session
    }
}

func makeServerStore() -> (APIServerStore, UserDefaults, String) {
    let name = "APIServerStoreTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return (APIServerStore(defaults: defaults, production: nil), defaults, name)
}
