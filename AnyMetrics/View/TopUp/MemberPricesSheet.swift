import SwiftUI

/// Informational Pro credit prices. Kept as a standalone view so the sheet does not capture `TopUpView`.
struct MemberPricesSheet: View {
    private typealias Constants = TopUpView.Constants

    var memberOffers: [CreditOffer]
    var regularOffers: [CreditOffer]
    var isLoading: Bool
    var loadFailed: Bool
    var onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            closeButton
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && memberOffers.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if memberOffers.isEmpty {
            Text(
                loadFailed
                    ? AnyMetricsStrings.TopUp.loadFailed
                    : AnyMetricsStrings.TopUp.empty
            )
            .font(Constants.fontSubtitle)
            .foregroundColor(Constants.secondaryColor)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, Constants.horizontalPadding)
        } else {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(memberOffers) { offer in
                        row(offer)
                    }
                }
                .padding(.horizontal, Constants.horizontalPadding)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
        }
    }

    private var closeButton: some View {
        Button {
            ImpactHelper.impactLight()
            onClose()
        } label: {
            Text(AnyMetricsStrings.Common.close)
                .font(Constants.fontButton)
                .foregroundColor(Constants.textColor)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Constants.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: Constants.buttonCorner, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Constants.horizontalPadding)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }

    private func row(_ offer: CreditOffer) -> some View {
        let regular = regularOffers.first { $0.credits == offer.credits }
        let proSavings = regular.flatMap { offer.proSavingsPercent(comparedTo: $0) }
        return VStack(alignment: .leading, spacing: 10) {
            if offer.isBest || proSavings != nil {
                badges(isBest: offer.isBest, savingsPercent: proSavings)
            }
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(GenerationCountLabel.text(offer.credits))
                        .font(Constants.fontRow)
                        .foregroundColor(Constants.textColor)
                    Text(AnyMetricsStrings.TopUp.perGeneration(offer.perCreditPrice))
                        .font(Constants.fontCaption)
                        .foregroundColor(offer.isBest ? Constants.textColor : Constants.secondaryColor)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(offer.displayPrice)
                        .font(Constants.fontPrice)
                        .foregroundColor(Constants.textColor)
                    if let regular, regular.displayPrice != offer.displayPrice {
                        Text(regular.displayPrice)
                            .font(Constants.fontCaption)
                            .foregroundColor(Constants.secondaryColor)
                            .strikethrough(true, color: Constants.secondaryColor)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Constants.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: Constants.cardCorner, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("topup.product.\(offer.id)")
    }

    @ViewBuilder
    private func badges(isBest: Bool, savingsPercent: Int?) -> some View {
        if isBest || savingsPercent != nil {
            HStack(spacing: 6) {
                if isBest {
                    Text(AnyMetricsStrings.TopUp.best)
                        .font(Constants.fontBadge)
                        .lineLimit(1)
                        .foregroundColor(Constants.badgeInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(LinearGradient(gradient: Constants.accent, startPoint: .leading, endPoint: .trailing))
                        .clipShape(Capsule())
                }
                if let savings = savingsPercent {
                    Text(AnyMetricsStrings.TopUp.save("\(savings)%"))
                        .font(Constants.fontBadge)
                        .lineLimit(1)
                        .foregroundColor(Constants.textColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Constants.chipFill)
                        .clipShape(Capsule())
                }
            }
        }
    }
}
