import SwiftUI
import AnyMetricsShared

extension GalleryView {

    struct CatalogSection: View {
        var groups: [GalleryItem]
        var isPicker: Bool
        var dashboardIDs: Set<UUID>

        var onAdd: (Metric, String) -> Void
        var onRemoveFromDashboard: (UUID) -> Void
        var onLockedAdd: () -> Void

        var body: some View {
            ForEach(groups, id: \.self) { group in
                Section {
                    ForEach(group.metrics, id: \.self) { metric in
                        ItemView(
                            metric: metric,
                            addMetric: { picked in
                                onAdd(picked, group.name)
                            },
                            removeMetric: onRemoveFromDashboard,
                            alreadyAdded: !isPicker && dashboardIDs.contains(metric.id),
                            onLockedAdd: {
                                ImpactHelper.impactButton()
                                onLockedAdd()
                            }
                        )
                        .buttonStyle(PlainButtonStyle())
                        .listRowSeparator(.hidden)
                        .galleryListRowSurface()
                        .galleryMetricRowSpacing()
                    }
                } header: {
                    Text(group.name).font(Constants.sectionFont)
                }
                .galleryListRowSurface()
            }
        }
    }
}
