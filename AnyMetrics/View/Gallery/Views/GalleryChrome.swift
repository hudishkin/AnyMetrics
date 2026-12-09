import SwiftUI
import AnyMetricsShared

extension GalleryView {

    struct NoResultsOverlay: View {
        var onSend: () -> Void

        var body: some View {
            VStack(alignment: .center) {
                Text(AnyMetricsStrings.Gallery.noMetricMessage)
                    .font(Constants.itemDefaultFont)
                    .foregroundColor(AnyMetricsAsset.Assets.secondaryText.swiftUIColor)
                    .multilineTextAlignment(.center)
                    .padding()
                Button(action: onSend) {
                    Text(AnyMetricsStrings.Gallery.Button.send)
                        .font(Constants.itemTitleFont)
                        .foregroundColor(AnyMetricsAsset.Assets.baseText.swiftUIColor)
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
    }

    struct TopUpSheet: View {
        var balance: Int
        var paid: Bool
        var onPurchased: () -> Void
        var onClose: () -> Void

        var body: some View {
            NavigationStack {
                TopUpView(
                    balance: balance,
                    paid: paid,
                    mode: .subscription,
                    showsModePicker: false,
                    source: AnalyticsEvents.PaywallSource.galleryLocked,
                    onPurchased: onPurchased
                )
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            ImpactHelper.impactButton()
                            onClose()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundColor(AnyMetricsAsset.Assets.baseText.swiftUIColor)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(AnyMetricsStrings.Common.close)
                    }
                }
            }
        }
    }
}

extension View {
    @ViewBuilder
    func galleryActionRow() -> some View {
        self
            .tint(AnyMetricsAsset.Assets.baseText.swiftUIColor)
            .listRowSeparator(.hidden)
            .galleryListRowSurface()
    }

    @ViewBuilder
    func galleryListRowSurface() -> some View {
        if #available(iOS 26.0, *) {
            listRowBackground(Color.clear)
        } else {
            self
        }
    }

    @ViewBuilder
    func galleryMetricRowSpacing() -> some View {
        if #available(iOS 26.0, *) {
            listRowInsets(.vertical, GalleryView.Constants.itemRowSpacing)
        } else {
            self
        }
    }
}

private struct GallerySearchFocusObserver: View {
    @Environment(\.isSearching)
    private var isSearching
    @Binding
    var isActive: Bool

    var body: some View {
        Color.clear
            .accessibilityHidden(true)
            .onAppear { isActive = isSearching }
            .onChange(of: isSearching) { searching in
                withAnimation {
                    isActive = searching
                }
            }
    }
}

extension GalleryView {
    /// Forwards `isSearching` into gallery list chrome (hide action rows).
    struct SearchFocusObserver: View {
        @Binding var isActive: Bool

        var body: some View {
            GallerySearchFocusObserver(isActive: $isActive)
        }
    }
}
