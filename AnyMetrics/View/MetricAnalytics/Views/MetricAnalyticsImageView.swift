import SwiftUI
import Charts
import AnyMetricsShared

struct MetricAnalyticsImageView: View {
    let snapshot: MetricAnalyticsSnapshot
    let report: MetricImageReport

    var body: some View {
        let peak = max(report.days.map(\.count).max() ?? 1, 1)
        VStack(alignment: .leading, spacing: MetricAnalyticsStyle.sectionSpacing) {
            MetricAnalyticsChart(
                period: snapshot.period,
                domain: MetricAnalyticsStyle.barDomain(snapshot),
                dates: report.days.map(\.start),
                yDomain: 0...Double(peak),
                axisThrough: snapshot.domainEnd,
                value: { date in
                    let count = report.days.first { $0.start == date }?.count ?? 0
                    return "\(count)"
                }
            ) { selected in
                ForEach(report.days) { day in
                    BarMark(
                        x: .value(AnyMetricsStrings.Metric.Analytics.day, day.start, unit: .day),
                        y: .value(AnyMetricsStrings.Metric.Analytics.snapshots, day.count)
                    )
                    .foregroundStyle(barColor(day, selected: selected))
                }
            }

            MetricAnalyticsStatsView(items: [
                (AnyMetricsStrings.Metric.Analytics.snapshots, "\(report.snapshots)"),
                (AnyMetricsStrings.Metric.Analytics.sources, "\(report.sources)"),
                (AnyMetricsStrings.Metric.Analytics.activeDays, "\(report.activeDays)")
            ])

            if snapshot.recordedDays < snapshot.period.days {
                MetricAnalyticsFootnotesView(
                    recordedDays: snapshot.recordedDays,
                    periodDays: snapshot.period.days
                )
            }
        }
    }

    private func barColor(_ day: MetricCountDay, selected: Date?) -> Color {
        guard let selected else { return MetricAnalyticsStyle.line }
        return day.start == selected ? MetricAnalyticsStyle.line : MetricAnalyticsStyle.line.opacity(0.35)
    }
}
