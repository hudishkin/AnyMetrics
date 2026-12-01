import SwiftUI
import AnyMetricsShared

extension TopUpView {

    @ViewBuilder
    var purchaseBar: some View {
        switch viewState.state.mode {
        case .credits:
            creditsPurchaseBar
        case .subscription:
            if !isPro {
                subscriptionPurchaseBar
            }
        }
    }

    private var creditsPurchaseBar: some View {
        let offer = selectedCredit
        let ready = offer != nil && !viewState.state.isLoading
        let title = offer.map { AnyMetricsStrings.TopUp.buy($0.displayPrice) }
            ?? AnyMetricsStrings.TopUp.loading
        return VStack(spacing: 14) {
            creditBenefits
            VStack(spacing: 10) {
                buyButton(
                    title: ready ? title : AnyMetricsStrings.TopUp.loading,
                    enabled: ready
                )
                legalLinks
            }
        }
        .padding(.horizontal, Constants.horizontalPadding)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .background(Color(uiColor: .systemBackground))
    }

    private var subscriptionPurchaseBar: some View {
        let offer = selectedSubscription
        let ready = offer != nil && !viewState.state.isLoading
        let title = offer.map { AnyMetricsStrings.TopUp.Pro.subscribe($0.displayPrice) }
            ?? AnyMetricsStrings.TopUp.loading
        return VStack(spacing: 10) {
            buyButton(
                title: ready ? title : AnyMetricsStrings.TopUp.loading,
                enabled: ready
            )
            legalLinks
        }
        .padding(.horizontal, Constants.horizontalPadding)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .background(Color(uiColor: .systemBackground))
    }

    var creditBenefits: some View {
        VStack(alignment: .leading, spacing: 8) {
            benefit(icon: "infinity", text: AnyMetricsStrings.TopUp.noExpiry)
            benefit(icon: "checkmark.seal", text: AnyMetricsStrings.TopUp.oneTime)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    func benefit(icon: String, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Constants.textColor)
                .frame(width: 22)
            Text(text)
                .font(Constants.fontBenefit)
                .foregroundColor(Constants.textColor)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    func buyButton(title: String, enabled: Bool = true, action: (() -> Void)? = nil) -> some View {
        PrimaryActionButton(
            title: title,
            isEnabled: enabled,
            isLoading: viewState.state.isPurchasing,
            accessibilityIdentifier: "topup.buy"
        ) {
            if let action {
                action()
            } else {
                viewState.trigger(.purchase)
            }
        }
    }

    var legalLinks: some View {
        HStack(spacing: 8) {
            Link(AnyMetricsStrings.TopUp.terms, destination: AppConfig.Urls.terms)
            Text("·")
            Link(AnyMetricsStrings.Info.privacy, destination: AppConfig.Urls.privacyPolicy)
        }
        .font(Constants.fontLegal)
        .foregroundColor(Constants.secondaryColor)
        .tint(Constants.secondaryColor)
    }

    var selectedCredit: CreditOffer? {
        viewState.state.offers.first { $0.id == viewState.state.selectedCreditID }
    }

    var selectedSubscription: SubscriptionOffer? {
        viewState.state.subscriptions.first { $0.id == viewState.state.selectedSubscriptionID }
    }
}
