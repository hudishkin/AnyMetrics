import VVSI
import Foundation
import AnyMetricsShared

extension GalleryView {
    struct VState: StateProtocol {
        var galleryItems: [GalleryItem] = []
        /// Personal catalog rows for the current query (or full list when search is empty).
        var personalItems: [Metric] = []
        var showLoading: Bool = false
        var showSendRequestMetric: Bool = false
    }

    enum VAction: ActionProtocol {
        case onAppear
        /// `personal` is a snapshot of the local personal catalog at trigger time.
        case search(String, personal: [Metric])
    }

    enum VNotification: NotificationProtocol {
        case error(String)
    }
}
