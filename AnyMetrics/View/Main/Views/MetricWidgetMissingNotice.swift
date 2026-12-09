import SwiftUI

struct MetricWidgetMissingNotice: View {

    private var textColor: Color { AnyMetricsAsset.Assets.baseText.swiftUIColor }
    private var warningColor: Color { AnyMetricsAsset.Assets.red.swiftUIColor }
    private var cardBackground: Color { AnyMetricsAsset.Assets.galleryItemBackground.swiftUIColor }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(warningColor)
                .padding(.top, 1)

            Text(AnyMetricsStrings.Metric.widgetMissing)
                .font(.system(size: 14, weight: .regular))
                .foregroundColor(textColor)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
        .cornerRadius(18)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("metric.widgetMissing")
    }
}

#if DEBUG
#Preview {
    MetricWidgetMissingNotice()
        .padding()
        .preferredColorScheme(.dark)
}
#endif
