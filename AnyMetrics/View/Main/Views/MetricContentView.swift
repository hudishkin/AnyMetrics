import SwiftUI
import AnyMetricsShared

struct MetricContentView: View {

    var metric: Metric
    var resultImageURL: URL? = nil

    var body: some View {
        MetricWidgetDesignView(
            metric: metric,
            palette: .init(
                textColor: Constants.textColor,
                textErrorColor: Constants.textErrorColor,
                textSuccessColor: Constants.textSuccessColor,
                secondaryText: Constants.secondaryText,
                statusGoodLabel: Constants.statusGoodLabel,
                statusBadLabel: Constants.statusBadLabel,
                emptyLabel: Constants.emptyLabel,
                errorLabel: Constants.errorLabel
            ),
            useGlassEffect: metric.resolvedAppearance.small.background.usesGlassEffect,
            resultImageURL: resultImageURL
        )
    }
}

fileprivate enum Constants {
    #if WIDGET_EXTENSION
    static let textColor = WidgetExtensionAsset.metricText.swiftUIColor
    static let textErrorColor = WidgetExtensionAsset.red.swiftUIColor
    static let textSuccessColor = Color(red: 0.16, green: 0.52, blue: 0.30)
    static let secondaryText = WidgetExtensionAsset.secondaryText.swiftUIColor
    static let statusGoodLabel = WidgetExtensionStrings.Metric.Value.good
    static let statusBadLabel = WidgetExtensionStrings.Metric.Value.bad
    static let emptyLabel = WidgetExtensionStrings.Metric.Value.empty
    static let errorLabel = WidgetExtensionStrings.Metric.Value.error
    #else
    static let textColor = AnyMetricsAsset.Assets.metricText.swiftUIColor
    static let textErrorColor = AnyMetricsAsset.Assets.red.swiftUIColor
    static let textSuccessColor = Color(red: 0.16, green: 0.52, blue: 0.30)
    static let secondaryText = AnyMetricsAsset.Assets.secondaryText.swiftUIColor
    static let statusGoodLabel = AnyMetricsStrings.Metric.Value.good
    static let statusBadLabel = AnyMetricsStrings.Metric.Value.bad
    static let emptyLabel = AnyMetricsStrings.Metric.Value.empty
    static let errorLabel = AnyMetricsStrings.Metric.Value.error
    #endif
}

#if DEBUG
struct MetricContentView_Previews: PreviewProvider {
    static var previews: some View {
        MetricContentView(metric: Mocks.metricJsonWithError)
            .previewLayout(.sizeThatFits)
            .frame(width: 200, height: 200, alignment: .center)
        MetricContentView(metric: Mocks.metricJson)
            .previewLayout(.sizeThatFits)
            .frame(width: 200, height: 200, alignment: .center)

        MetricContentView(metric: Mocks.metricCheckWithError)
            .previewLayout(.sizeThatFits)
            .frame(width: 200, height: 200, alignment: .center)

        MetricContentView(metric: Mocks.metricCheck)
            .previewLayout(.sizeThatFits)
            .frame(width: 200, height: 200, alignment: .center)
    }
}
#endif
