import SwiftUI

extension TopUpView {

    /// Pro tab: benefit list; member prices open in a sheet.
    @ViewBuilder
    var subscriptionContent: some View {
        VStack(spacing: 24) {
            subscriptionBenefits
            if !isPro, viewState.state.subscriptions.isEmpty, !viewState.state.isLoading {
                emptyState(
                    message: viewState.state.loadFailed
                        ? AnyMetricsStrings.TopUp.Pro.loadFailed
                        : AnyMetricsStrings.TopUp.Pro.empty
                )
            }
        }
    }

    var subscriptionBenefits: some View {
        VStack(alignment: .leading, spacing: 20) {
            memberPricesBenefitRow
            benefitRow(
                icon: "bolt.fill",
                titlePrefix: AnyMetricsStrings.TopUp.Pro.benefitMonthlyCreditsPrefix,
                titleHighlight: AnyMetricsStrings.TopUp.Pro.benefitMonthlyCreditsHighlight,
                titleSuffix: AnyMetricsStrings.TopUp.Pro.benefitMonthlyCreditsSuffix,
                detail: AnyMetricsStrings.TopUp.Pro.benefitMonthlyCreditsDetail
            )
            benefitRow(
                icon: "sparkles",
                titlePrefix: AnyMetricsStrings.TopUp.Pro.benefitMetricsPrefix,
                titleHighlight: AnyMetricsStrings.TopUp.Pro.benefitMetricsHighlight,
                titleSuffix: AnyMetricsStrings.TopUp.Pro.benefitMetricsSuffix,
                detail: AnyMetricsStrings.TopUp.Pro.benefitMetricsDetail
            )
            benefitRow(
                icon: "chart.xyaxis.line",
                titlePrefix: AnyMetricsStrings.TopUp.Pro.benefitHistoryPrefix,
                titleHighlight: AnyMetricsStrings.TopUp.Pro.benefitHistoryHighlight,
                titleSuffix: AnyMetricsStrings.TopUp.Pro.benefitHistorySuffix,
                detail: AnyMetricsStrings.TopUp.Pro.benefitHistoryDetail
            )
            benefitRow(
                icon: "arrow.triangle.2.circlepath",
                title: AnyMetricsStrings.TopUp.Pro.benefitCancel,
                detail: AnyMetricsStrings.TopUp.Pro.benefitCancelDetail
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private var memberPricesBenefitRow: some View {
        let title = memberDiscountTitle
        return Button {
            guard !viewState.state.isPurchasing else { return }
            ImpactHelper.impactLight()
            showsMemberPrices = true
        } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "tag.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(Constants.textColor)
                    .frame(width: 28, height: 28)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    HighlightedTitle(
                        prefix: title.prefix,
                        highlight: title.highlight,
                        suffix: title.suffix,
                        font: Constants.fontRow,
                        baseColor: Constants.textColor,
                        highlightStyle: .gradient(Constants.accent)
                    )
                    Text(AnyMetricsStrings.TopUp.Pro.benefitDiscountDetail)
                        .font(Constants.fontCaption)
                        .foregroundColor(Constants.secondaryColor)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Constants.secondaryColor)
                    .padding(.top, 4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title.prefix + title.highlight + title.suffix)
        .accessibilityIdentifier("topup.pro.member-prices")
    }

    /// Pro vs regular — same basis as `MemberPricesSheet` badges.
    private var memberDiscountTitle: (prefix: String, highlight: String, suffix: String) {
        if let percent = CreditOffer.maxProSavingsPercent(
            memberOffers: viewState.state.memberOffers,
            regularOffers: viewState.state.regularOffers
        ) {
            return (
                AnyMetricsStrings.TopUp.Pro.benefitDiscountPrefix,
                AnyMetricsStrings.TopUp.Pro.benefitDiscountHighlight("\(percent)%"),
                AnyMetricsStrings.TopUp.Pro.benefitDiscountSuffix
            )
        }
        return ("", AnyMetricsStrings.TopUp.Pro.benefitDiscountHighlightFallback, "")
    }

    func benefitRow(icon: String, title: String, detail: String? = nil) -> some View {
        benefitRow(icon: icon, titlePrefix: "", titleHighlight: "", titleSuffix: title, detail: detail)
    }

    func benefitRow(
        icon: String,
        titlePrefix: String,
        titleHighlight: String,
        titleSuffix: String,
        detail: String? = nil
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Constants.textColor)
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 4) {
                HighlightedTitle(
                    prefix: titlePrefix,
                    highlight: titleHighlight,
                    suffix: titleSuffix,
                    font: Constants.fontRow,
                    baseColor: Constants.textColor,
                    highlightStyle: .gradient(Constants.accent)
                )
                if let detail {
                    Text(detail)
                        .font(Constants.fontCaption)
                        .foregroundColor(Constants.secondaryColor)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(titlePrefix + titleHighlight + titleSuffix)
    }
}
