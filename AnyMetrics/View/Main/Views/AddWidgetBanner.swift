import SwiftUI

struct AddWidgetBanner: View {

    let action: () -> Void

    private var textColor: Color { AnyMetricsAsset.Assets.baseText.swiftUIColor }
    private var secondaryColor: Color { AnyMetricsAsset.Assets.secondaryText.swiftUIColor }
    private var cardBackground: Color { AnyMetricsAsset.Assets.galleryItemBackground.swiftUIColor }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "plus.rectangle.on.rectangle")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(textColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text(AnyMetricsStrings.WidgetGuide.bannerTitle)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(textColor)
                    Text(AnyMetricsStrings.WidgetGuide.bannerSubtitle)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundColor(secondaryColor)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(secondaryColor)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .cornerRadius(18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("main.addWidgetBanner")
    }
}

#if DEBUG
#Preview {
    AddWidgetBanner {}
        .padding()
        .preferredColorScheme(.dark)
}
#endif
