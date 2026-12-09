import SwiftUI

struct MetricActionsMenuView: View {

    var onRefresh: () -> Void
    var onHistory: () -> Void
    var onAnalytics: () -> Void
    var onCopyValue: () -> Void
    var onEditWithAI: () -> Void
    var onEditRequest: () -> Void
    var onEditTheme: () -> Void
    var onDuplicate: () -> Void
    var onExport: () -> Void
    var onShare: () -> Void
    var onDelete: () -> Void
    var deleteTitle: String = AnyMetricsStrings.Metric.Actions.delete
    var deleteIcon: String = "trash"
    var deleteIsDestructive: Bool = true

    var body: some View {
        MetricMenuSheet {
            VStack(alignment: .leading, spacing: MetricMenuMetrics.sectionSpacing) {
                VStack(alignment: .leading, spacing: MetricMenuMetrics.rowSpacing) {
                    MetricMenuRow(
                        title: AnyMetricsStrings.Metric.Actions.updateValue,
                        icon: "arrow.clockwise",
                        accessibilityIdentifier: "metric.menu.refresh",
                        action: onRefresh
                    )
                    MetricMenuRow(
                        title: AnyMetricsStrings.Metric.Actions.copyValue,
                        icon: "doc.on.clipboard",
                        accessibilityIdentifier: "metric.menu.copy",
                        action: onCopyValue
                    )
                    MetricMenuRow(
                        title: AnyMetricsStrings.Metric.Actions.history,
                        icon: "clock.arrow.circlepath",
                        accessibilityIdentifier: "metric.menu.history",
                        action: onHistory
                    )
                    MetricMenuRow(
                        title: AnyMetricsStrings.Metric.Analytics.title,
                        icon: "chart.xyaxis.line",
                        accessibilityIdentifier: "metric.menu.analytics",
                        action: onAnalytics
                    )
                }

                Divider()
                    .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: MetricMenuMetrics.rowSpacing) {
                    // MetricMenuRow(
                    //     title: AnyMetricsStrings.Metric.Actions.editWithAi,
                    //     icon: "sparkles",
                    //     action: onEditWithAI
                    // )
                    MetricMenuRow(
                        title: AnyMetricsStrings.Metric.Actions.duplicate,
                        icon: "doc.on.doc",
                        accessibilityIdentifier: "metric.menu.duplicate",
                        action: onDuplicate
                    )
                    MetricMenuRow(
                        title: AnyMetricsStrings.Metric.Actions.editRequest,
                        icon: "link",
                        accessibilityIdentifier: "metric.menu.editRequest",
                        action: onEditRequest
                    )
                    MetricMenuRow(
                        title: AnyMetricsStrings.Metric.Actions.editTheme,
                        icon: "paintpalette",
                        accessibilityIdentifier: "metric.menu.editTheme",
                        action: onEditTheme
                    )
                }

                Divider()
                    .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: MetricMenuMetrics.rowSpacing) {
                    MetricMenuRow(
                        title: AnyMetricsStrings.Metric.Actions.export,
                        icon: "square.and.arrow.up.on.square",
                        accessibilityIdentifier: "metric.menu.export",
                        action: onExport
                    )
                    MetricMenuRow(
                        title: AnyMetricsStrings.Metric.Actions.share,
                        icon: "square.and.arrow.up",
                        accessibilityIdentifier: "metric.menu.share",
                        action: onShare
                    )
                }

                Divider()
                    .padding(.vertical, 4)

                MetricMenuRow(
                    title: deleteTitle,
                    icon: deleteIcon,
                    color: deleteIsDestructive ? MetricMenuMetrics.deleteColor : MetricMenuMetrics.textColor,
                    accessibilityIdentifier: "metric.menu.delete",
                    action: onDelete
                )
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("metric.menu.root")
        }
    }
}

/// Bottom sheet used by metric actions and the history sample menu.
struct MetricMenuSheet<Content: View>: View {

    @ViewBuilder var content: () -> Content

    @State
    private var sheetHeight: CGFloat = 120

    var body: some View {
        content()
            .padding(.horizontal, MetricMenuMetrics.horizontalPadding)
            .padding(.top, MetricMenuMetrics.topPadding)
            .padding(.bottom, MetricMenuMetrics.bottomPadding)
            .fixedSize(horizontal: false, vertical: true)
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .preference(key: ActionsSheetHeightPreferenceKey.self, value: proxy.size.height)
                }
            )
            .onPreferenceChange(ActionsSheetHeightPreferenceKey.self) { height in
                guard height > 0 else { return }
                sheetHeight = height
            }
            .modifier(ActionsFittedSheetModifier(height: sheetHeight))
    }
}

struct MetricMenuRow: View {
    let title: String
    let icon: String
    var color: Color = MetricMenuMetrics.textColor
    var accessibilityIdentifier: String? = nil
    let action: () -> Void

    var body: some View {
        Button {
            ImpactHelper.impactLight()
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: MetricMenuMetrics.iconSize, weight: .medium))
                    .frame(width: MetricMenuMetrics.iconWidth, alignment: .center)
                Text(title)
                    .font(MetricMenuMetrics.fontRow)
                Spacer(minLength: 0)
            }
            .foregroundColor(color)
            .frame(minHeight: MetricMenuMetrics.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(title)
        .modifier(MetricMenuAccessibilityIdentifier(accessibilityIdentifier))
    }
}

private struct MetricMenuAccessibilityIdentifier: ViewModifier {
    let identifier: String?

    init(_ identifier: String?) {
        self.identifier = identifier
    }

    func body(content: Content) -> some View {
        if let identifier, !identifier.isEmpty {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}

private enum MetricMenuMetrics {
    static let sectionSpacing: CGFloat = 8
    static let rowSpacing: CGFloat = 2
    static let iconSize: CGFloat = 20
    static let iconWidth: CGFloat = 24
    static let horizontalPadding: CGFloat = 16
    static let topPadding: CGFloat = 8
    static let bottomPadding: CGFloat = 12
    static let rowHeight: CGFloat = 44
    static let textColor = AnyMetricsAsset.Assets.baseText.swiftUIColor
    static let deleteColor = AnyMetricsAsset.Assets.red.swiftUIColor
    static let fontRow = Font.system(size: 17, weight: .regular, design: .default)
}

private struct ActionsSheetHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct ActionsFittedSheetModifier: ViewModifier {
    let height: CGFloat

    func body(content: Content) -> some View {
        content
            .presentationDetents([.height(height)])
            .presentationDragIndicator(.visible)
    }
}

#if DEBUG
#Preview {
    MetricActionsMenuView(
        onRefresh: {},
        onHistory: {},
        onAnalytics: {},
        onCopyValue: {},
        onEditWithAI: {},
        onEditRequest: {},
        onEditTheme: {},
        onDuplicate: {},
        onExport: {},
        onShare: {},
        onDelete: {}
    )
    .preferredColorScheme(.dark)
}
#endif
