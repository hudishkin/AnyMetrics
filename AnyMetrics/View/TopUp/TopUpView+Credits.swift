import SwiftUI

extension TopUpView {

    @ViewBuilder
    var creditPacks: some View {
        if viewState.state.offers.isEmpty {
            if !viewState.state.isLoading {
                emptyState(
                    message: viewState.state.loadFailed
                        ? AnyMetricsStrings.TopUp.loadFailed
                        : AnyMetricsStrings.TopUp.empty
                )
            }
        } else {
            VStack(spacing: 10) {
                ForEach(viewState.state.offers) { offer in
                    creditCard(offer)
                }
            }
        }
    }

    @ViewBuilder
    func creditCard(_ offer: CreditOffer, interactive: Bool = true) -> some View {
        let selected = interactive && offer.id == viewState.state.selectedCreditID
        let body = creditCardBody(offer, selected: selected, interactive: interactive)
        if interactive {
            Button {
                guard !viewState.state.isPurchasing else { return }
                ImpactHelper.impactLight()
                viewState.trigger(.selectCredit(offer.id))
            } label: {
                body
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("topup.product.\(offer.id)")
        } else {
            body
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("topup.product.\(offer.id)")
        }
    }

    private func creditCardBody(_ offer: CreditOffer, selected: Bool, interactive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if offer.isBest || offer.savingsPercent != nil {
                badges(offer)
                    .padding(.leading, interactive ? Constants.checkColumn : 0)
            }
            HStack(alignment: .center, spacing: 14) {
                if interactive {
                    selectionMark(selected: selected)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(GenerationCountLabel.text(offer.credits))
                        .font(Constants.fontRow)
                        .foregroundColor(Constants.textColor)
                    Text(AnyMetricsStrings.TopUp.perGeneration(offer.perCreditPrice))
                        .font(Constants.fontCaption)
                        .foregroundColor(offer.isBest ? Constants.textColor : Constants.secondaryColor)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(offer.displayPrice)
                    .font(Constants.fontPrice)
                    .foregroundColor(Constants.textColor)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Constants.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: Constants.cardCorner, style: .continuous))
        .overlay {
            if interactive {
                cardStroke(selected: selected, best: offer.isBest)
            }
        }
        .contentShape(Rectangle())
    }

    func selectionMark(selected: Bool) -> some View {
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 22, weight: .semibold))
            .foregroundColor(selected ? Constants.textColor : Constants.secondaryColor)
    }

    func badges(_ offer: CreditOffer) -> some View {
        HStack(spacing: 6) {
            if offer.isBest {
                Text(AnyMetricsStrings.TopUp.best)
                    .font(Constants.fontBadge)
                    .lineLimit(1)
                    .foregroundColor(Constants.badgeInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(LinearGradient(gradient: Constants.accent, startPoint: .leading, endPoint: .trailing))
                    .clipShape(Capsule())
            }
            if let savings = offer.savingsPercent {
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

    @ViewBuilder
    func cardStroke(selected: Bool, best: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Constants.cardCorner, style: .continuous)
        if selected, best {
            AIGradientBorder(cornerRadius: Constants.cardCorner)
        } else if selected {
            shape.strokeBorder(Constants.textColor.opacity(0.45), lineWidth: 1.5)
        }
    }
}
