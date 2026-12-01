import Foundation
import VVSI

extension TopUpView {

    enum PurchaseMode: String, CaseIterable, Identifiable, Equatable {
        case credits
        case subscription

        var id: String { rawValue }
    }

    struct VState: StateProtocol {
        var balance: Int
        var paid: Bool
        var mode: PurchaseMode
        /// Packs for the Credits tab (member SKUs when Pro, otherwise regular).
        var offers: [CreditOffer] = []
        /// Regular (non‑member) packs — for strikethrough under Pro prices.
        var regularOffers: [CreditOffer] = []
        /// Discounted Pro packs.
        var memberOffers: [CreditOffer] = []
        var subscriptions: [SubscriptionOffer] = []
        var selectedCreditID: String?
        var selectedSubscriptionID: String?
        var isLoading = true
        var isPurchasing = false
        var loadFailed = false
    }

    enum VAction: ActionProtocol {
        case load
        case setMode(PurchaseMode)
        case selectCredit(String)
        case purchase
        /// Buys a credit pack even while the Pro tab is open.
        case purchaseCredit(String)
        case restore
        case manageSubscription
    }

    enum VNotification: NotificationProtocol {
        case error(String)
        case purchased
    }
}
