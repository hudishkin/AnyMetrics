import SwiftUI
import AnyMetricsShared

extension GalleryView {

    struct PersonalSection: View {
        var items: [Metric]
        var isSearching: Bool
        var showsEmptyOnPersonalTab: Bool
        var isPicker: Bool
        var dashboardIDs: Set<UUID>

        var onAdd: (Metric) -> Void
        var onRemoveFromDashboard: (UUID) -> Void
        var onRequestDelete: (Metric) -> Void

        var body: some View {
            if items.isEmpty && showsEmptyOnPersonalTab {
                emptyState
                    .listRowSeparator(.hidden)
                    .galleryListRowSurface()
            } else if isSearching && !items.isEmpty {
                Section {
                    ForEach(items, id: \.id) { metric in
                        row(metric)
                    }
                } header: {
                    Text(AnyMetricsStrings.Catalog.personal).font(Constants.sectionFont)
                }
            } else if !items.isEmpty {
                ForEach(items, id: \.id) { metric in
                    row(metric)
                }
            }
        }

        private var emptyState: some View {
            VStack(spacing: Constants.emptySpacing) {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: Constants.emptyIconSize, weight: .light))
                    .accessibilityHidden(true)
                Text(AnyMetricsStrings.Catalog.empty)
                    .font(Constants.emptyFont)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundColor(AnyMetricsAsset.Assets.secondaryText.swiftUIColor)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, Constants.emptyHorizontalPadding)
            .padding(.vertical, Constants.emptyVerticalPadding)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("catalog.personal.empty")
        }

        private func row(_ metric: Metric) -> some View {
            ItemView(
                metric: metric,
                addMetric: onAdd,
                removeMetric: onRemoveFromDashboard,
                alreadyAdded: !isPicker && dashboardIDs.contains(metric.id)
            )
            .buttonStyle(PlainButtonStyle())
            .listRowSeparator(.hidden)
            .galleryListRowSurface()
            .galleryMetricRowSpacing()
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if !isPicker {
                    Button(role: .destructive) {
                        onRequestDelete(metric)
                    } label: {
                        Text(AnyMetricsStrings.Catalog.delete)
                    }
                }
            }
        }
    }
}
