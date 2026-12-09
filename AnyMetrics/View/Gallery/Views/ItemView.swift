import SwiftUI
import AnyMetricsShared

extension GalleryView {

    struct ItemView: View {
        var metric: Metric
        var addMetric: (Metric) -> Void
        var removeMetric: (UUID) -> Void
        var alreadyAdded: Bool
        var onLockedAdd: (() -> Void)? = nil

        var body: some View {
            let description = metric.description.flatMap { $0.isEmpty ? nil : $0 }

            let metricID = metric.id.uuidString.lowercased()

            return ZStack(alignment: .topTrailing) {
                VStack(alignment: .leading, spacing: Constants.itemContentSpacing) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(metric.title)
                            .font(Constants.itemTitleFont)
                            .accessibilityIdentifier("catalog.metric.title.\(metricID)")
                        if metric.pro || metric.lock {
                            proTag
                        }
                    }
                    Text(metric.measure)
                        .font(Constants.itemDefaultBoldFont)
                        .foregroundColor(AnyMetricsAsset.Assets.secondaryText.swiftUIColor)

                    if let description {
                        Text(description)
                            .font(Constants.itemDefaultFont)
                            .foregroundColor(AnyMetricsAsset.Assets.secondaryText.swiftUIColor)
                            .padding(.top, Constants.bodyTopInset)
                    }

                    if let website = metric.website {
                        Link(website.absoluteString, destination: website)
                            .font(Constants.itemDefaultFont)
                            .padding(.top, description == nil ? Constants.bodyTopInset : 0)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Constants.itemContentPadding)
                .padding(.trailing, Constants.itemAccessoryTrailing)
                .modifier(GalleryItemCardBackground())
                if alreadyAdded {
                    Button {
                        removeMetric(metric.id)

                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 22, weight: .thin))
                            .foregroundColor(.white)
                            .frame(width: Constants.itemButtonSize, height: Constants.itemButtonSize, alignment: .center)
                            .contentShape(.interaction, Circle())
                    }
                    .modifier(GalleryRemoveButtonChrome())
                    .contentShape(.interaction, Circle())
                    .offset(Constants.itemButtonOffset)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(AnyMetricsStrings.Gallery.Button.unsubscribe)
                    .accessibilityIdentifier("catalog.metric.remove.\(metricID)")
                } else {

                    Button {
                        if metric.lock {
                            onLockedAdd?()
                        } else {
                            addMetric(metric)
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 22, weight: .thin))
                            .foregroundColor(AnyMetricsAsset.Assets.baseText.swiftUIColor)
                            .frame(width: Constants.itemButtonSize, height: Constants.itemButtonSize, alignment: .center)
                            .contentShape(.interaction, Circle())
                    }
                    .modifier(GalleryAddButtonChrome())
                    .contentShape(.interaction, Circle())
                    .offset(Constants.itemButtonOffset)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(AnyMetricsStrings.Gallery.Button.subscribe)
                    .accessibilityIdentifier("catalog.metric.add.\(metricID)")

                }

            }
        }

        private var proTag: some View {
            HStack(spacing: 3) {
                if metric.lock {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9, weight: .semibold))
                }
                Text("Pro")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundColor(AnyMetricsAsset.Assets.secondaryText.swiftUIColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                Capsule(style: .continuous)
                    .stroke(AnyMetricsAsset.Assets.secondaryText.swiftUIColor.opacity(0.45), lineWidth: 1)
            )
            .accessibilityElement(children: .combine)
            .accessibilityLabel(metric.lock ? "Pro, locked" : "Pro")
        }
    }

}

private struct GalleryRemoveButtonChrome: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .buttonStyle(.plain)
                .glassEffect(
                    .regular.tint(AnyMetricsAsset.Assets.red.swiftUIColor).interactive(),
                    in: Circle()
                )
                .contentShape(.interaction, Circle())
        } else {
            content.background(Circle().fill(AnyMetricsAsset.Assets.red.swiftUIColor))
        }
    }
}

private struct GalleryAddButtonChrome: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
                .contentShape(.interaction, Circle())
        } else {
            content.overlay {
                Circle()
                    .stroke(
                        AnyMetricsAsset.Assets.baseText.swiftUIColor,
                        lineWidth: GalleryView.Constants.itemButtonLine
                    )
            }
        }
    }
}

private struct GalleryItemCardBackground: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(
                .regular,
                in: RoundedRectangle(cornerRadius: GalleryView.Constants.itemCorner, style: .continuous)
            )
        } else {
            content
                .background(AnyMetricsAsset.Assets.galleryItemBackground.swiftUIColor)
                .cornerRadius(GalleryView.Constants.itemCorner)
        }
    }
}
