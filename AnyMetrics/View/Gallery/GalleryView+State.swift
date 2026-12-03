import VVSI
import Foundation
import AnyMetricsShared

extension GalleryView {

    enum AfterSignIn: Equatable {
        case generate
        case unlockPro
    }

    struct VState: StateProtocol {
        var galleryItems: [GalleryItem] = []
        /// Personal catalog rows for the current query (or full list when search is empty).
        var personalItems: [Metric] = []
        var showLoading = false
        var showSendRequestMetric = false

        var showGenerate = false
        var showAddMenu = false
        var showImportMenu = false
        var showSignIn = false
        var showTopUp = false
        var afterSignIn: AfterSignIn?

        var personalPendingDelete: Metric?
        var errorMessage: String?
    }

    enum VAction: ActionProtocol {
        case onAppear(isPicker: Bool)
        /// `personal` is a snapshot of the local personal catalog at trigger time.
        case search(String, personal: [Metric])

        case tapGenerate
        case tapLockedPro
        case signInDismissed(isSignedIn: Bool, isPro: Bool)
        case setGenerateOpen(Bool)
        case setAddMenuOpen(Bool)
        case setImportMenuOpen(Bool)
        case closeTopUp
        case topUpPurchased

        case addMetric(
            Metric,
            source: String,
            galleryGroup: String?,
            storeInPersonal: Bool,
            dismissGallery: Bool,
            isPicker: Bool
        )
        case removeFromDashboard(UUID)
        case requestDeletePersonal(Metric)
        case confirmDeletePersonal
        case cancelDeletePersonal
        case clearError
    }

    enum VNotification: NotificationProtocol {
        case error(String)
        /// View applies Main store updates (needs live dashboard / personal maps).
        case metricReady(
            Metric,
            source: String,
            galleryGroup: String?,
            storeInPersonal: Bool,
            dismissGallery: Bool,
            isPicker: Bool
        )
        case deletePersonalMetric(UUID)
        case removeFromDashboard(UUID)
        case migratePersonalCatalog
        case reloadGallery
    }
}
