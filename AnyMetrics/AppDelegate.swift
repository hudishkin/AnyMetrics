import SwiftUI
import FirebaseAnalytics
import FirebaseCore
import FirebaseCrashlytics

let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"

class AppDelegate: NSObject, UIApplicationDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil
    ) -> Bool {

        guard !isPreview else { return true }

#if DEBUG
        // Before any SwiftUI `.task` / gallery gate: Maestro clearState + launch args land here.
        MaestroSessionSeed.applyIfNeeded()
#endif

        FirebaseApp.configure()
        // The flag is persisted on device, so release builds must re-enable it explicitly.
#if DEBUG
        Analytics.setAnalyticsCollectionEnabled(false)
#else
        Analytics.setAnalyticsCollectionEnabled(true)
#endif
        PushNotificationService.shared.start()
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        PushNotificationService.shared.didRegister(deviceToken: deviceToken)
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        PushNotificationService.shared.didFailToRegister(error: error)
    }

}
