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
    private var started = false

    init(
        defaults: UserDefaults = .standard,
        servers: APIServerStore = .shared,
        tokens: SessionTokenStoring = KeychainSessionStore(),
        transport: @escaping (URLRequest) async throws -> (Data, HTTPURLResponse) = APIClient.urlSession
    ) {
        self.defaults = defaults
        self.servers = servers
        self.tokens = tokens
        self.transport = transport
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
            UIApplication.shared.registerForRemoteNotifications()
            await syncWithServer()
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

    /// Sends the stored token to the API. With a session the device is linked to the account.
    func syncWithServer() async {
        guard let deviceToken, !deviceToken.isEmpty else { return }
        let body = BuilderAPI.PushDeviceRequest(
            token: deviceToken,
            platform: .ios,
            locale: Locale.preferredLanguages.first,
            sandbox: Self.apnsSandbox
        )
        var client = makeClient()
        do {
            _ = try await client.registerPushDevice(body)
        } catch let error as BuilderAPI.ClientError where error.isUnauthorized {
            // A stale bearer must not block guest job pushes.
            client.token = nil
            _ = try? await client.registerPushDevice(body)
        } catch {
            #if DEBUG
            print("Push device register failed: \(error)")
            #endif
        }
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

    private func makeClient() -> APIClient {
        let server = servers.current
        return APIClient(
            baseURL: server.baseURL,
            token: tokens.load(serverID: server.id)?.token,
            transport: transport
        )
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
