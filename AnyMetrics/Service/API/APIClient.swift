import Foundation
import AnyMetricsShared

/// HTTP client for one Builder API base URL.
///
/// A 401 on a signed-in call means the stored session is no longer valid.
/// A 401 on Apple, Google, or GitHub sign-in rejects only that credential and
/// must not clear a session that is already stored.
struct APIClient {
    var baseURL: URL
    var token: String?
    var transport: (URLRequest) async throws -> (Data, HTTPURLResponse)

    func health() async throws -> BuilderAPI.Health {
        try await decode(method: "GET", path: "/health", authenticated: false, success: [200])
    }

    func signInProviders() async throws -> BuilderAPI.AuthProviders {
        try await decode(method: "GET", path: "/v1/auth/providers", authenticated: false, success: [200])
    }

    func signInWithApple(_ body: BuilderAPI.AppleSignIn) async throws -> BuilderAPI.Session {
        try await submit(method: "POST", path: "/v1/auth/apple", body: body, authenticated: false, success: [200])
    }

    func signInWithGoogle(_ body: BuilderAPI.GoogleSignIn) async throws -> BuilderAPI.Session {
        try await submit(method: "POST", path: "/v1/auth/google", body: body, authenticated: false, success: [200])
    }

    func signInWithGitHub(_ body: BuilderAPI.GitHubSignIn) async throws -> BuilderAPI.Session {
        try await submit(method: "POST", path: "/v1/auth/github", body: body, authenticated: false, success: [200])
    }

    func logOut() async throws {
        try await sendEmpty(method: "POST", path: "/v1/auth/logout", authenticated: true, success: [204])
    }

    func me() async throws -> BuilderAPI.Account {
        try await decode(method: "GET", path: "/v1/me", authenticated: true, success: [200])
    }

    func deleteAccount() async throws {
        try await sendEmpty(method: "DELETE", path: "/v1/me", authenticated: true, success: [204])
    }

    func billing() async throws -> BuilderAPI.Billing {
        try await decode(method: "GET", path: "/v1/billing", authenticated: true, success: [200])
    }

    /// Catalog for the Gallery tab. Auth is optional: a live session unlocks Pro cards.
    func gallery() async throws -> BuilderAPI.Gallery {
        var headers: [String: String] = [:]
        if let token, !token.isEmpty {
            headers["Authorization"] = "Bearer \(token)"
        }
        return try await decode(
            method: "GET",
            path: "/v1/gallery",
            headers: headers,
            authenticated: false,
            success: [200]
        )
    }

    /// Registers an APNs device token. Auth is optional: with a bearer the token is linked to the account.
    func registerPushDevice(_ body: BuilderAPI.PushDeviceRequest) async throws -> BuilderAPI.PushDevice {
        var headers: [String: String] = [:]
        if let token, !token.isEmpty {
            headers["Authorization"] = "Bearer \(token)"
        }
        return try await submit(
            method: "PUT",
            path: "/v1/push/devices",
            body: body,
            headers: headers,
            authenticated: false,
            success: [200]
        )
    }

    /// Removes an APNs device token. Auth is optional; a bad bearer is still 401 and removes nothing.
    func deletePushDevice(_ body: BuilderAPI.PushTokenRequest) async throws {
        var headers: [String: String] = [:]
        if let token, !token.isEmpty {
            headers["Authorization"] = "Bearer \(token)"
        }
        try await send(
            method: "DELETE",
            path: "/v1/push/devices",
            body: try Self.encode(body),
            headers: headers,
            authenticated: false,
            success: [204]
        )
    }

    func verifyAppleTransaction(_ body: BuilderAPI.AppleTransaction) async throws -> BuilderAPI.AppleTransactionResult {
        try await submit(
            method: "POST",
            path: "/v1/billing/apple/transactions",
            body: body,
            authenticated: true,
            success: [200]
        )
    }

    func generate(
        _ body: BuilderAPI.GenerateRequest,
        idempotencyKey: String? = nil,
        simulation: Bool = false
    ) async throws -> BuilderAPI.AcceptedJob {
        var headers: [String: String] = [:]
        if let idempotencyKey, !idempotencyKey.isEmpty {
            headers["Idempotency-Key"] = idempotencyKey
        }
        let query = simulation ? [URLQueryItem(name: "test", value: "1")] : []
        return try await submit(
            method: "POST",
            path: "/v1/metrics/generate",
            body: body,
            headers: headers,
            query: query,
            authenticated: true,
            success: [202]
        )
    }

    func validate(_ body: BuilderAPI.ValidateRequest) async throws -> BuilderAPI.ValidateResponse {
        try await submit(method: "POST", path: "/v1/metrics/validate", body: body, authenticated: false, success: [200])
    }

    func jobs() async throws -> BuilderAPI.JobList {
        try await decode(method: "GET", path: "/v1/jobs", authenticated: true, success: [200])
    }

    func job(_ id: UUID) async throws -> BuilderAPI.Job {
        // A job can originate on another device with a different parser.
        let profile = try Self.encoder.encode(RuntimeCapabilities.current)
        return try await decode(
            method: "GET",
            path: "/v1/jobs/\(id.uuidString.lowercased())",
            headers: ["X-AnyMetrics-Capabilities": String(decoding: profile, as: UTF8.self)],
            authenticated: true,
            success: [200]
        )
    }

    func answer(job id: UUID, text: String) async throws -> BuilderAPI.AcceptedJob {
        try await submit(
            method: "POST",
            path: "/v1/jobs/\(id.uuidString.lowercased())/answer",
            body: BuilderAPI.AnswerRequest(text: text),
            authenticated: true,
            success: [202]
        )
    }

    func cancel(job id: UUID) async throws -> BuilderAPI.CancelledJob {
        try await decode(
            method: "POST",
            path: "/v1/jobs/\(id.uuidString.lowercased())/cancel",
            authenticated: true,
            success: [200]
        )
    }

    static func urlSession(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw BuilderAPI.ClientError.invalidResponse
            }
            return (data, http)
        } catch let error as BuilderAPI.ClientError {
            throw error
        } catch let error as URLError {
            throw BuilderAPI.ClientError.transport(error)
        } catch {
            throw BuilderAPI.ClientError.transport(URLError(.unknown))
        }
    }
}

extension APIClient {
    fileprivate static let encoder = JSONEncoder()

    fileprivate static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            if let date = parseDate(value) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: value)
        }
        return decoder
    }()

    private func submit<Response: Decodable, Body: Encodable>(
        method: String,
        path: String,
        body: Body,
        headers: [String: String] = [:],
        query: [URLQueryItem] = [],
        authenticated: Bool,
        success: Set<Int>
    ) async throws -> Response {
        try await decode(
            method: method,
            path: path,
            body: try Self.encode(body),
            headers: headers,
            query: query,
            authenticated: authenticated,
            success: success
        )
    }

    private func decode<Response: Decodable>(
        method: String,
        path: String,
        body: Data? = nil,
        headers: [String: String] = [:],
        query: [URLQueryItem] = [],
        authenticated: Bool,
        success: Set<Int>
    ) async throws -> Response {
        let (data, response) = try await perform(
            method: method,
            path: path,
            body: body,
            headers: headers,
            query: query,
            authenticated: authenticated
        )
        guard success.contains(response.statusCode) else {
            throw BuilderAPI.ClientError.status(response.statusCode, Self.failure(from: data))
        }
        do {
            return try Self.decoder.decode(Response.self, from: data)
        } catch {
            throw BuilderAPI.ClientError.invalidResponse
        }
    }

    private func sendEmpty(
        method: String,
        path: String,
        authenticated: Bool,
        success: Set<Int>
    ) async throws {
        try await send(
            method: method,
            path: path,
            body: nil,
            headers: [:],
            authenticated: authenticated,
            success: success
        )
    }

    private func send(
        method: String,
        path: String,
        body: Data?,
        headers: [String: String],
        authenticated: Bool,
        success: Set<Int>
    ) async throws {
        let (data, response) = try await perform(
            method: method,
            path: path,
            body: body,
            headers: headers,
            authenticated: authenticated
        )
        guard success.contains(response.statusCode) else {
            throw BuilderAPI.ClientError.status(response.statusCode, Self.failure(from: data))
        }
    }

    private func perform(
        method: String,
        path: String,
        body: Data?,
        headers: [String: String],
        query: [URLQueryItem] = [],
        authenticated: Bool
    ) async throws -> (Data, HTTPURLResponse) {
        guard let url = Self.url(path: path, query: query, relativeTo: baseURL) else {
            throw BuilderAPI.ClientError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let appVersion = Bundle.appVersion()
        if !appVersion.isEmpty {
            request.setValue(appVersion, forHTTPHeaderField: "X-AnyMetrics-App-Version")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }
        if authenticated {
            guard let token, !token.isEmpty else {
                throw BuilderAPI.ClientError.missingSession
            }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return try await transport(request)
    }

    private static func url(path: String, query: [URLQueryItem], relativeTo baseURL: URL) -> URL? {
        guard let url = URL(string: path, relativeTo: baseURL)?.absoluteURL,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        if !query.isEmpty {
            components.queryItems = query
        }
        return components.url
    }

    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        let data = try encoder.encode(value)
        let json = try JSONSerialization.jsonObject(with: data)
        return try JSONSerialization.data(withJSONObject: strippingNulls(json))
    }

    private static func strippingNulls(_ value: Any) -> Any {
        if let dictionary = value as? [String: Any] {
            var copy: [String: Any] = [:]
            for (key, item) in dictionary where !(item is NSNull) {
                copy[key] = strippingNulls(item)
            }
            return copy
        }
        if let array = value as? [Any] {
            return array.map { strippingNulls($0) }
        }
        return value
    }

    private static func failure(from data: Data) -> BuilderAPI.Failure? {
        guard !data.isEmpty else { return nil }
        if let envelope = try? decoder.decode(ErrorEnvelope.self, from: data) {
            return envelope.error
        }
        if let fastify = try? decoder.decode(FastifyError.self, from: data) {
            return BuilderAPI.Failure(code: nil, message: fastify.message, balance: nil, required: nil)
        }
        return nil
    }

    private static func parseDate(_ value: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) {
            return date
        }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: value)
    }

    private struct ErrorEnvelope: Decodable {
        var error: BuilderAPI.Failure
    }

    private struct FastifyError: Decodable {
        var statusCode: Int
        var message: String
    }
}
