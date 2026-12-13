import Foundation
import UIKit
import UserNotifications

/// Asks for APNs permission, keeps the hex device token, and registers it with the Builder API.
@MainActor
final class PushNotificationService: NSObject, ObservableObject {
    static let shared = PushNotificationService()

    private static let tokenKey = "push.deviceToken"

    /// Hex APNs token ready for `PUT /v1/push/devices`.
    @Published private(set) var deviceToken: String?

    /// Job to open after a push tap. Gallery consumes this when it appears.
    @Published private(set) var pendingJobID: UUID?

    private let defaults: UserDefaults
    private let transport: (URLRequest) async throws -> (Data, HTTPURLResponse)
    private let servers: APIServerStore
    private let tokens: SessionTokenStoring
    /// Clears AuthSession after a rejected bearer so the UI matches a guest push registration.
    private let invalidateSession: @MainActor (_ serverID: String) -> Void
    private var started = false

    init(
        defaults: UserDefaults = .standard,
        servers: APIServerStore = .shared,
        tokens: SessionTokenStoring = KeychainSessionStore(),
        transport: @escaping (URLRequest) async throws -> (Data, HTTPURLResponse) = APIClient.urlSession,
        invalidateSession: @escaping @MainActor (_ serverID: String) -> Void = { AuthSession.shared.dropSession(serverID: $0) }
    ) {
        self.defaults = defaults
        self.servers = servers
        self.tokens = tokens
        self.transport = transport
        self.invalidateSession = invalidateSession
        super.init()
        if let stored = defaults.string(forKey: Self.tokenKey), !stored.isEmpty {
            deviceToken = stored
        }
    }

    /// Request permission and register for remote notifications. Safe to call more than once.
    func start() {
        guard !isPreview, !started else { return }
        started = true
        UNUserNotificationCenter.current().delegate = self
        Task {
            let center = UNUserNotificationCenter.current()
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            // `didRegister` and the launch task after `restore()` send the token.
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    func didRegister(deviceToken data: Data) {
        let hex = data.map { String(format: "%02x", $0) }.joined()
        guard !hex.isEmpty else { return }
        deviceToken = hex
        defaults.set(hex, forKey: Self.tokenKey)
        Task { await syncWithServer() }
    }

    func didFailToRegister(error: Error) {
        #if DEBUG
        print("APNs registration failed: \(error.localizedDescription)")
        #endif
    }

    enum SyncResult: Equatable {
        case registered(userId: UUID?)
        case missingToken
        case failed(String)
    }

    /// Asks the system for a fresh APNs device token.
    func requestSystemToken() {
        UIApplication.shared.registerForRemoteNotifications()
    }

    /// Sends the stored token to the API. With a session the device is linked to the account.
    ///
    /// Auth rules (OpenAPI):
    /// - signed in → `Authorization: Bearer` so the device is linked to the account;
    /// - no session → omit the header (guest device);
    /// - present but dead bearer → HTTP 401: drop the session, omit the header, register as guest.
    @discardableResult
    func syncWithServer() async -> SyncResult {
        guard let deviceToken, !deviceToken.isEmpty else { return .missingToken }
        let body = BuilderAPI.PushDeviceRequest(
            token: deviceToken,
            platform: .ios,
            locale: Locale.preferredLanguages.first,
            sandbox: Self.apnsSandbox
        )
        let server = servers.current
        let bearer = tokens.load(serverID: server.id)?.token

        if let bearer, !bearer.isEmpty {
            do {
                let device = try await client(for: server, bearer: bearer).registerPushDevice(body)
                return .registered(userId: device.userId)
            } catch let error as BuilderAPI.ClientError {
                guard case .status(401, _) = error else {
                    return .failed(ErrorMessageFormatter.message(for: error))
                }
                // Dead bearer must not stick around while the device registers as a guest.
                invalidateSession(server.id)
            } catch {
                #if DEBUG
                print("Push device register failed: \(error)")
                #endif
                return .failed(ErrorMessageFormatter.message(for: error))
            }
        }

        do {
            let device = try await client(for: server, bearer: nil).registerPushDevice(body)
            return .registered(userId: device.userId)
        } catch {
            #if DEBUG
            print("Push device register failed: \(error)")
            #endif
            return .failed(ErrorMessageFormatter.message(for: error))
        }
    }

    /// Unlinks this device from the account after logout or account deletion, then keeps it as a guest.
    /// A guest `PUT` alone does not remove an existing account link on the server.
    func unlinkFromAccount() async {
        guard let deviceToken, !deviceToken.isEmpty else { return }
        let server = servers.current
        try? await client(for: server, bearer: nil)
            .deletePushDevice(BuilderAPI.PushTokenRequest(token: deviceToken))
        await syncWithServer()
    }

    private func client(for server: APIServer, bearer: String?) -> APIClient {
        APIClient(baseURL: server.baseURL, token: bearer, transport: transport)
    }

    /// Opens the generate screen for this job when Gallery is ready.
    func openJob(_ jobID: UUID) {
        pendingJobID = jobID
    }

    func takePendingJobID() -> UUID? {
        let id = pendingJobID
        pendingJobID = nil
        return id
    }

    /// Handles a delivered APNs payload. `openUI` is true when the user tapped the notification.
    func handle(userInfo: [AnyHashable: Any], openUI: Bool) async {
        guard let payload = Self.decodePayload(userInfo) else { return }
        // A tap can launch the app before the launch task restored the session.
        if !AuthSession.shared.isReady {
            await AuthSession.shared.restore()
        }
        switch payload.kind {
        case .metricFound, .metricError, .metricQuestion:
            if let jobID = payload.jobId {
                await GenerationJobService.shared.wake(jobID: jobID)
                if openUI {
                    openJob(jobID)
                }
            }
        case .balanceToppedUp, .subscriptionUpdated:
            _ = await AuthSession.shared.refreshAccount()
        case .unknown:
            break
        }
    }

    nonisolated static func decodePayload(_ userInfo: [AnyHashable: Any]) -> BuilderAPI.PushPayload? {
        guard JSONSerialization.isValidJSONObject(userInfo),
              let data = try? JSONSerialization.data(withJSONObject: userInfo) else {
            return nil
        }
        return try? JSONDecoder().decode(BuilderAPI.PushPayload.self, from: data)
    }

    /// Development builds talk to APNs sandbox; TestFlight and App Store use production.
    nonisolated static var apnsSandbox: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }
}

extension PushNotificationService: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let userInfo = notification.request.content.userInfo
        Task { @MainActor in
            await handle(userInfo: userInfo, openUI: false)
        }
        completionHandler([.banner, .sound, .badge])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        Task { @MainActor in
            await handle(userInfo: userInfo, openUI: true)
            completionHandler()
        }
    }
}
