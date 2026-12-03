import SwiftUI
import Charts
import AnyMetricsShared

struct MetricAnalyticsNumericView: View {
    let metric: Metric
    let snapshot: MetricAnalyticsSnapshot
    let report: MetricNumericReport

    var body: some View {
        VStack(alignment: .leading, spacing: MetricAnalyticsStyle.sectionSpacing) {
            MetricAnalyticsChart(
                period: snapshot.period,
                domain: MetricAnalyticsStyle.xDomain(snapshot),
                dates: report.points.map(\.start),
                value: { date in
                    let amount = report.points.first { $0.start == date }?.value ?? report.current
                    return MetricAnalyticsStyle.valueText(amount, measure: metric.measure)
                }
            ) { selected in
                ForEach(report.points) { point in
                    AreaMark(
                        x: .value(AnyMetricsStrings.Metric.Analytics.day, point.start, unit: .day),
                        y: .value(metric.title, point.value)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [
                                MetricAnalyticsStyle.line.opacity(0.28),
                                MetricAnalyticsStyle.line.opacity(0.02)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.linear)

                    LineMark(
                        x: .value(AnyMetricsStrings.Metric.Analytics.day, point.start, unit: .day),
                        y: .value(metric.title, point.value)
                    )
                    .foregroundStyle(MetricAnalyticsStyle.line)
                    .interpolationMethod(.linear)
                    .lineStyle(StrokeStyle(lineWidth: 2))

                    if point.start == selected || (point.observed && snapshot.period.days <= 30) {
                        PointMark(
                            x: .value(AnyMetricsStrings.Metric.Analytics.day, point.start, unit: .day),
                            y: .value(metric.title, point.value)
                        )
                        .foregroundStyle(MetricAnalyticsStyle.line)
                        .symbolSize(point.start == selected ? 48 : 24)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(metric.title))
            .accessibilityValue(Text(MetricAnalyticsStyle.valueText(report.current, measure: metric.measure)))

            MetricAnalyticsStatsView(items: [
                (AnyMetricsStrings.Metric.Analytics.current, MetricAnalyticsStyle.valueText(report.current, measure: metric.measure)),
                (AnyMetricsStrings.Metric.Analytics.change, MetricAnalyticsStyle.changeText(report)),
                (AnyMetricsStrings.Metric.Analytics.minimum, MetricAnalyticsStyle.valueText(report.minimum, measure: metric.measure)),
                (AnyMetricsStrings.Metric.Analytics.maximum, MetricAnalyticsStyle.valueText(report.maximum, measure: metric.measure)),
                (AnyMetricsStrings.Metric.Analytics.average, MetricAnalyticsStyle.valueText(report.average, measure: metric.measure))
            ])

            MetricAnalyticsFootnotesView(
                recordedDays: snapshot.recordedDays,
                periodDays: snapshot.period.days,
                showsNumericNote: true
            )
        }
    }
}
