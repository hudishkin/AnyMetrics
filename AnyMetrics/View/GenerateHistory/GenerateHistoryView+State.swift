import Foundation
import VVSI

extension GenerateHistoryView {

    struct Item: Identifiable, Equatable {
        var id: UUID
        var prompt: String
        var status: BuilderAPI.JobStatus
        var createdAt: Date
        var detail: String?
        /// Failed with a draft that still needs a key or account from the user.
        var needsAuthorization: Bool = false
    }

    struct VState: StateProtocol {
        var items: [Item] = []
        /// How many rows are on screen. Grows via `.loadMore`.
        var visibleCount = 0
        var isLoading = true
        var isRefreshing = false
        var isLoadingMore = false
        var loadFailed = false

        var visibleItems: [Item] {
            Array(items.prefix(visibleCount))
        }

        var hasMore: Bool {
            visibleCount < items.count
        }
    }

    enum VAction: ActionProtocol {
        case load
        case refresh
        case loadMore
    }

    enum VNotification: NotificationProtocol {
        case error(String)
    }
}
