import Foundation

#if DEBUG
/// Seeds a Builder API session from Maestro / XCUITest launch arguments.
///
/// Pass string UserDefaults launch args:
/// - `maestroSessionToken` — opaque Bearer from stage
/// - `maestroUserID` — account UUID
///
/// Must run before UI that checks `AuthSession` — ideally in `AppDelegate`.
/// `launchApp.clearState` wipes Keychain, so the token has to arrive on the same launch.
enum MaestroSessionSeed {
    static let tokenKey = "maestroSessionToken"
    static let userIDKey = "maestroUserID"

    /// Writes launch-arg credentials to Keychain. Gates should use `AuthSession.hasSession`.
    @MainActor
    static func applyIfNeeded(
        tokens: SessionTokenStoring = KeychainSessionStore(),
        servers: APIServerStore = .shared
    ) {
        let token = stringValue(tokenKey)
        let userRaw = stringValue(userIDKey)
        guard let token, !token.isEmpty else {
            debugPrint("[Maestro] seed skipped: no \(tokenKey) in UserDefaults/ProcessInfo")
            debugPrint("[Maestro] ProcessInfo.arguments=\(ProcessInfo.processInfo.arguments)")
            return
        }
        guard let userRaw, let userID = UUID(uuidString: userRaw) else {
            debugPrint("[Maestro] seed skipped: invalid \(userIDKey)=\(userRaw ?? "<nil>")")
            return
        }
        let serverID = servers.current.id
        do {
            try tokens.save(
                StoredSession(token: token, userID: userID),
                serverID: serverID
            )
        } catch {
            debugPrint("[Maestro] seed Keychain save failed: \(error)")
            return
        }
        log(.init(token: token, userID: userID), serverID: serverID, source: "launchArgs")
    }

    /// Prints `.env` lines for Maestro. Call after a real sign-in or restore.
    /// Pro accounts print `MAESTRO_PRO_*`; Free accounts print `MAESTRO_*`.
    static func log(
        _ session: StoredSession,
        serverID: String,
        source: String,
        isPro: Bool = false
    ) {
        debugPrint("[Maestro] session ready (\(source)), serverID=\(serverID), pro=\(isPro)")
        debugPrint("[Maestro] paste into .env:")
        if isPro {
            debugPrint("MAESTRO_PRO_SESSION_TOKEN=\(session.token)")
            debugPrint("MAESTRO_PRO_USER_ID=\(session.userID.uuidString.lowercased())")
        } else {
            debugPrint("MAESTRO_SESSION_TOKEN=\(session.token)")
            debugPrint("MAESTRO_USER_ID=\(session.userID.uuidString.lowercased())")
        }
    }

    private static func stringValue(_ key: String) -> String? {
        if let value = UserDefaults.standard.string(forKey: key)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !value.isEmpty {
            return value
        }
        // Maestro / XCUITest: `-key value` pairs in process arguments.
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-\(key)"),
           args.index(after: index) < args.endIndex {
            let value = args[args.index(after: index)]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        // Some runners pass `key=value`.
        if let paired = args.first(where: { $0.hasPrefix("\(key)=") }) {
            let value = String(paired.dropFirst(key.count + 1))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        return nil
    }
}
#endif
