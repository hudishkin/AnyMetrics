import Combine
import Foundation
import StoreKit
import UIKit
import VVSI

extension TopUpView {
    final class Interactor: ViewStateInteractorProtocol, InitialStateProtocol {

        typealias S = VState
        typealias A = VAction
        typealias N = VNotification

        let notifications: PassthroughSubject<N, Never> = .init()
        let initialState: VState

        private let store: CreditProductLoading
        private let source: String
        private var generation = 0

        init(
            balance: Int,
            paid: Bool,
            mode: PurchaseMode = .credits,
            source: String = AnalyticsEvents.PaywallSource.profile,
            store: CreditProductLoading = StoreKitCreditStore()
        ) {
            self.store = store
            self.source = source
            initialState = VState(balance: balance, paid: paid, mode: mode)
        }

        @MainActor
        func execute(
            _ state: @escaping CurrentState<S>,
            _ action: VAction,
            _ updater: @escaping StateUpdater<S>
        ) {
            switch action {
            case .load:
                Task { await self.load(state: state, updater: updater) }
            case .setMode(let mode):
                AnalyticsEvents.paywallModeChanged(mode: mode.rawValue, source: source)
                Task { await updater { $0.mode = mode } }
            case .selectCredit(let id):
                AnalyticsEvents.paywallProductSelected(
                    productID: id,
                    kind: AnalyticsEvents.PurchaseKind.credits,
                    source: source
                )
                Task { await updater { $0.selectedCreditID = id } }
            case .purchase:
                Task { await self.purchase(productID: nil, state: state, updater: updater) }
            case .purchaseCredit(let id):
                Task { await self.purchase(productID: id, state: state, updater: updater) }
            case .restore:
                Task { await self.restore(state: state, updater: updater) }
            case .manageSubscription:
                Task { await self.manageSubscription() }
            }
        }

        @MainActor
        private func load(
            state: @escaping CurrentState<S>,
            updater: @escaping StateUpdater<S>
        ) async {
            let token = nextGeneration()
            await updater {
                $0.isLoading = true
                $0.loadFailed = false
            }
            do {
                async let freeLoad = store.load(forPro: false)
                async let memberLoad = store.load(forPro: true)
                async let subscriptionLoad = store.loadSubscriptions()
                let freeOffers = try await freeLoad
                let memberOffers = try await memberLoad
                let subscriptions = try await subscriptionLoad
                guard isCurrent(token) else { return }
                let current = await state()
                let keptCredit = current?.selectedCreditID
                let keptSubscription = current?.selectedSubscriptionID
                let recovered = await store.recover()
                guard isCurrent(token) else { return }
                if let recovered {
                    remember(recovered)
                    AnalyticsEvents.purchaseRecovered(
                        productID: recovered.productId,
                        credits: CreditCatalog.credits(for: recovered.productId)
                    )
                }
                _ = await AuthSession.shared.refreshAccount()
                let pro = isPro
                let offers = pro ? memberOffers : freeOffers
                guard isCurrent(token) else { return }
                await updater {
                    Self.applyCredits(offers, keepingID: keptCredit, preferringCredits: nil, to: &$0)
                    $0.regularOffers = freeOffers
                    $0.memberOffers = memberOffers
                    $0.subscriptions = subscriptions
                    if let keptSubscription, subscriptions.contains(where: { $0.id == keptSubscription }) {
                        $0.selectedSubscriptionID = keptSubscription
                    } else {
                        $0.selectedSubscriptionID = subscriptions.first?.id
                    }
                    if let recovered {
                        $0.balance = recovered.balance
                        $0.paid = true
                    }
                    $0.isLoading = false
                    $0.loadFailed = false
                }
            } catch {
                guard isCurrent(token) else { return }
                await updater {
                    $0.isLoading = false
                    $0.loadFailed = true
                }
                AnalyticsEvents.paywallProductsFailed(source: source, error: error)
                notifications.send(.error(ErrorMessageFormatter.message(for: error)))
            }
        }

        @MainActor
        private func purchase(
            productID overrideID: String?,
            state: @escaping CurrentState<S>,
            updater: @escaping StateUpdater<S>
        ) async {
            guard let current = await state(), !current.isPurchasing else { return }
            let productID: String?
            if let overrideID {
                productID = overrideID
            } else if current.mode == .credits {
                productID = current.selectedCreditID
            } else {
                productID = current.selectedSubscriptionID
            }
            guard let productID else { return }
            let kind = purchaseKind(for: productID, mode: current.mode)
            let isMember = CreditCatalog.isMember(productID)
            AnalyticsEvents.purchaseStarted(
                productID: productID,
                kind: kind,
                isMember: isMember,
                source: source
            )
            let token = nextGeneration()
            await updater { $0.isPurchasing = true }
            do {
                let result = try await store.purchase(productID: productID)
                guard isCurrent(token) else { return }
                let wasPro = isPro
                let previousCredits = current.memberOffers
                    .first { $0.id == current.selectedCreditID }?.credits
                    ?? current.offers.first { $0.id == current.selectedCreditID }?.credits
                remember(result)
                _ = await AuthSession.shared.refreshAccount()
                var memberOffers = current.memberOffers
                var regularOffers = current.regularOffers
                if memberOffers.isEmpty || (!wasPro && isPro) {
                    memberOffers = (try? await store.load(forPro: true)) ?? memberOffers
                }
                if regularOffers.isEmpty {
                    regularOffers = (try? await store.load(forPro: false)) ?? regularOffers
                }
                guard isCurrent(token) else { return }
                let nowPro = isPro
                let offers = nowPro ? memberOffers : regularOffers
                await updater {
                    $0.balance = result.balance
                    $0.paid = true
                    $0.isPurchasing = false
                    $0.memberOffers = memberOffers
                    $0.regularOffers = regularOffers
                    Self.applyCredits(
                        offers,
                        keepingID: nil,
                        preferringCredits: previousCredits,
                        to: &$0
                    )
                }
                let pricing = pricing(for: productID, in: current)
                AnalyticsEvents.purchaseSucceeded(
                    productID: productID,
                    kind: kind,
                    credits: CreditCatalog.credits(for: productID),
                    isMember: isMember,
                    source: source,
                    value: pricing?.price,
                    currency: pricing?.currency,
                    transactionID: result.transactionId
                )
                ImpactHelper.success()
                notifications.send(.purchased)
            } catch CreditPurchaseError.cancelled {
                guard isCurrent(token) else { return }
                await updater { $0.isPurchasing = false }
                AnalyticsEvents.purchaseCancelled(productID: productID, kind: kind, source: source)
            } catch CreditPurchaseError.pending {
                guard isCurrent(token) else { return }
                await updater { $0.isPurchasing = false }
                AnalyticsEvents.purchasePending(productID: productID, kind: kind, source: source)
                notifications.send(.error(AnyMetricsStrings.TopUp.pending))
            } catch CreditPurchaseError.unavailable {
                guard isCurrent(token) else { return }
                await updater { $0.isPurchasing = false }
                AnalyticsEvents.purchaseFailed(
                    productID: productID,
                    kind: kind,
                    source: source,
                    error: CreditPurchaseError.unavailable
                )
                notifications.send(.error(AnyMetricsStrings.TopUp.unavailable))
            } catch {
                guard isCurrent(token) else { return }
                await updater { $0.isPurchasing = false }
                AnalyticsEvents.purchaseFailed(
                    productID: productID,
                    kind: kind,
                    source: source,
                    error: error
                )
                notifications.send(.error(ErrorMessageFormatter.message(for: error)))
            }
        }

        @MainActor
        private func restore(
            state: @escaping CurrentState<S>,
            updater: @escaping StateUpdater<S>
        ) async {
            guard let current = await state(), !current.isPurchasing else { return }
            AnalyticsEvents.restoreStarted(source: source)
            let token = nextGeneration()
            await updater { $0.isPurchasing = true }
            do {
                let result = try await store.restore()
                _ = await AuthSession.shared.refreshAccount()
                guard isCurrent(token) else { return }
                if let result {
                    remember(result)
                }
                let memberOffers = (try? await store.load(forPro: true)) ?? current.memberOffers
                let regularOffers = (try? await store.load(forPro: false)) ?? current.regularOffers
                let nowPro = isPro
                let offers = nowPro ? memberOffers : regularOffers
                guard isCurrent(token) else { return }
                await updater {
                    if let result {
                        $0.balance = result.balance
                        $0.paid = true
                    }
                    $0.memberOffers = memberOffers
                    $0.regularOffers = regularOffers
                    Self.applyCredits(offers, keepingID: current.selectedCreditID, preferringCredits: nil, to: &$0)
                    $0.isPurchasing = false
                }
                ImpactHelper.success()
                let restored = result != nil || nowPro
                AnalyticsEvents.restoreCompleted(
                    result: restored
                        ? AnalyticsEvents.RestoreResult.restored
                        : AnalyticsEvents.RestoreResult.nothing,
                    source: source
                )
                if restored {
                    notifications.send(.purchased)
                }
            } catch {
                guard isCurrent(token) else { return }
                await updater { $0.isPurchasing = false }
                AnalyticsEvents.restoreCompleted(
                    result: AnalyticsEvents.RestoreResult.failed,
                    source: source
                )
                notifications.send(.error(ErrorMessageFormatter.message(for: error)))
            }
        }

        @MainActor
        private func manageSubscription() async {
            AnalyticsEvents.subscriptionManageOpened(source: AnalyticsEvents.SubscriptionManageSource.paywall)
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive })
                ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
            else {
                notifications.send(.error(AnyMetricsStrings.TopUp.unavailable))
                return
            }
            do {
                try await AppStore.showManageSubscriptions(in: scene)
                _ = await AuthSession.shared.refreshAccount()
            } catch {
                notifications.send(.error(ErrorMessageFormatter.message(for: error)))
            }
        }

        /// Sets credit offers and picks a selection: keep ID, else match credits, else best pack.
        private static func applyCredits(
            _ offers: [CreditOffer],
            keepingID: String?,
            preferringCredits: Int?,
            to state: inout VState
        ) {
            state.offers = offers
            if let keepingID, offers.contains(where: { $0.id == keepingID }) {
                state.selectedCreditID = keepingID
            } else if let preferringCredits,
                      let match = offers.first(where: { $0.credits == preferringCredits }) {
                state.selectedCreditID = match.id
            } else {
                state.selectedCreditID = offers.first { $0.isBest }?.id
            }
        }

        @MainActor
        private func remember(_ result: BuilderAPI.AppleTransactionResult) {
            guard var account = AuthSession.shared.account else { return }
            account.balance = result.balance
            account.paid = true
            if let subscription = result.subscription {
                account.subscription = subscription
            }
            AuthSession.shared.remember(account)
        }

        private func purchaseKind(for productID: String, mode: PurchaseMode) -> String {
            if SubscriptionCatalog.contains(productID) {
                return AnalyticsEvents.PurchaseKind.subscription
            }
            if CreditCatalog.credits(for: productID) != nil {
                return AnalyticsEvents.PurchaseKind.credits
            }
            return mode == .subscription
                ? AnalyticsEvents.PurchaseKind.subscription
                : AnalyticsEvents.PurchaseKind.credits
        }

        private func pricing(for productID: String, in state: VState) -> (price: Decimal, currency: String)? {
            let credits = state.offers + state.memberOffers + state.regularOffers
            if let offer = credits.first(where: { $0.id == productID }) {
                return (offer.price, offer.currencyCode)
            }
            if let offer = state.subscriptions.first(where: { $0.id == productID }) {
                return (offer.price, offer.currencyCode)
            }
            return nil
        }

        private func nextGeneration() -> Int {
            generation += 1
            return generation
        }

        private func isCurrent(_ token: Int) -> Bool {
            token == generation
        }

        @MainActor
        private var isPro: Bool {
            AuthSession.shared.account?.subscription.pro == true
        }
    }
}
