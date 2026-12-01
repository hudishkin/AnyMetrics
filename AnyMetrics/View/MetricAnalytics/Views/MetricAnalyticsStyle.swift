import SwiftUI
import Charts
import AnyMetricsShared

enum MetricAnalyticsStyle {
    static let text = AnyMetricsAsset.Assets.baseText.swiftUIColor
    static let secondary = AnyMetricsAsset.Assets.secondaryText.swiftUIColor
    static let card = AnyMetricsAsset.Assets.galleryItemBackground.swiftUIColor
    static let line = AnyMetricsAsset.Assets.baseText.swiftUIColor
    static let good = AnyMetricsAsset.Assets.metricGood.swiftUIColor
    static let bad = AnyMetricsAsset.Assets.metricBad.swiftUIColor
    static let chartHeight: CGFloat = 180
    static let statusHeight: CGFloat = 96
    static let padding: CGFloat = 16
    static let sectionSpacing: CGFloat = 16
    static let cardCorner: CGFloat = 18
    static let gridSpacing: CGFloat = 12

    static let fontTitle = Font.system(size: 17, weight: .semibold)
    static let fontHero = Font.system(size: 34, weight: .semibold, design: .rounded)
    static let fontSection = Font.system(size: 17, weight: .semibold)
    static let fontValue = Font.system(size: 17, weight: .semibold)
    static let fontPhrase = Font.system(size: 20, weight: .semibold)
    static let fontBody = Font.system(size: 16, weight: .regular)
    static let fontLabel = Font.system(size: 13, weight: .regular)
    static let fontFootnote = Font.system(size: 14, weight: .regular)
    static let fontAxis = Font.system(size: 11, weight: .regular)

    static func xDomain(_ snapshot: MetricAnalyticsSnapshot) -> ClosedRange<Date> {
        let pad: TimeInterval = 12 * 60 * 60
        return snapshot.domainStart.addingTimeInterval(-pad)...snapshot.domainEnd.addingTimeInterval(pad)
    }

    /// Day bars span `[midnight, next midnight)`. The line-chart domain stops 12h after the
    /// last midnight, which clips the final bar and leaves a gap before the first one.
    static func barDomain(_ snapshot: MetricAnalyticsSnapshot) -> ClosedRange<Date> {
        let inset: TimeInterval = 8 * 60 * 60
        let day: TimeInterval = 24 * 60 * 60
        return snapshot.domainStart.addingTimeInterval(-inset)
            ... snapshot.domainEnd.addingTimeInterval(day + inset)
    }

    static func xValues(_ period: MetricAnalyticsPeriod) -> AxisMarkValues {
        switch period {
        case .week:
            return .stride(by: .day, count: 1)
        case .month:
            return .stride(by: .day, count: 7)
        case .quarter:
            return .stride(by: .month, count: 1)
        case .year:
            return .stride(by: .month, count: 2)
        }
    }

    static func xFormat(_ period: MetricAnalyticsPeriod) -> Date.FormatStyle {
        switch period {
        case .week:
            return .dateTime.weekday(.narrow)
        case .month:
            return .dateTime.day()
        case .quarter, .year:
            return .dateTime.month(.abbreviated)
        }
    }

    @AxisContentBuilder
    static func xAxis(_ period: MetricAnalyticsPeriod, through end: Date? = nil) -> some AxisContent {
        AxisMarks(values: xValues(period)) { value in
            let visible = value.as(Date.self).map { date in
                guard let end else { return true }
                return date <= end
            } ?? true
            if visible {
                AxisGridLine()
                AxisValueLabel(format: xFormat(period))
                    .font(fontAxis)
            }
        }
    }

    static func statusColor(_ state: MetricDayState) -> Color {
        switch state {
        case .good:
            return good
        case .bad:
            return bad
        case .unknown:
            return secondary.opacity(0.25)
        }
    }

    static func valueText(_ value: Double, measure: String) -> String {
        let number = formatNumber(value)
        let unit = measure.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !unit.isEmpty, unit.count <= 8 else { return number }
        return "\(number) \(unit)"
    }

    static func changeText(_ report: MetricNumericReport) -> String {
        let delta = formatSigned(report.change)
        guard let ratio = report.changeRatio else { return delta }
        return "\(delta) (\(formatSignedPercent(ratio)))"
    }

    static func shareText(_ share: Double?) -> String {
        guard let share else { return AnyMetricsStrings.Metric.Value.empty }
        return formatPercent(share)
    }

    static func dayText(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }

    static func kindTitle(_ kind: MetricPhraseKind) -> String {
        switch kind {
        case .inspiring:
            return AnyMetricsStrings.Metric.Analytics.Kind.inspiring
        case .negative:
            return AnyMetricsStrings.Metric.Analytics.Kind.negative
        case .fact:
            return AnyMetricsStrings.Metric.Analytics.Kind.fact
        }
    }

    private static func formatNumber(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = abs(value - value.rounded()) < 0.000_001 ? 0 : 2
        formatter.minimumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private static func formatSigned(_ value: Double) -> String {
        if value > 0 {
            return "+" + formatNumber(value)
        }
        return formatNumber(value)
    }

    private static func formatPercent(_ ratio: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .percent
        formatter.maximumFractionDigits = abs(ratio) < 0.1 && ratio != 0 ? 1 : 0
        formatter.minimumFractionDigits = 0
        return formatter.string(from: NSNumber(value: ratio)) ?? ""
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EE d MMM")
        return formatter
    }()

    private static func formatSignedPercent(_ ratio: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .percent
        formatter.maximumFractionDigits = abs(ratio) < 0.1 && ratio != 0 ? 1 : 0
        formatter.minimumFractionDigits = 0
        formatter.positivePrefix = "+"
        return formatter.string(from: NSNumber(value: ratio)) ?? ""
    }
}

struct MetricAnalyticsCard<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: MetricAnalyticsStyle.cardCorner, style: .continuous)
                    .fill(MetricAnalyticsStyle.card)
            )
    }
}

struct MetricAnalyticsStatsView: View {
    let items: [(String, String)]

    private let columns = [
        GridItem(.flexible(), spacing: MetricAnalyticsStyle.gridSpacing),
        GridItem(.flexible(), spacing: MetricAnalyticsStyle.gridSpacing)
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: MetricAnalyticsStyle.gridSpacing) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.0)
                        .font(MetricAnalyticsStyle.fontLabel)
                        .foregroundColor(MetricAnalyticsStyle.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(item.1)
                        .font(MetricAnalyticsStyle.fontValue)
                        .foregroundColor(MetricAnalyticsStyle.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(MetricAnalyticsStyle.padding)
                .background(
                    RoundedRectangle(cornerRadius: MetricAnalyticsStyle.cardCorner, style: .continuous)
                        .fill(MetricAnalyticsStyle.card)
                )
                .gridCellColumns(items.count.isMultiple(of: 2) || index < items.count - 1 ? 1 : 2)
            }
        }
    }
}

struct MetricAnalyticsFootnotesView: View {
    let recordedDays: Int
    let periodDays: Int
    var showsNumericNote = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if recordedDays == 0 {
                note(AnyMetricsStrings.Metric.Analytics.held)
            } else if recordedDays < periodDays {
                note(AnyMetricsStrings.Metric.Analytics.coverage("\(recordedDays)", "\(periodDays)"))
            }
            if showsNumericNote, recordedDays > 0 {
                note(AnyMetricsStrings.Metric.Analytics.numericFootnote)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(MetricAnalyticsStyle.fontFootnote)
            .foregroundColor(MetricAnalyticsStyle.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
