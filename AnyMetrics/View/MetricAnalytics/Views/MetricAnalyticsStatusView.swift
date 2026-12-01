import SwiftUI
import Charts
import AnyMetricsShared

struct MetricAnalyticsStatusView: View {
    let snapshot: MetricAnalyticsSnapshot
    let report: MetricStatusReport

    var body: some View {
        VStack(alignment: .leading, spacing: MetricAnalyticsStyle.sectionSpacing) {
            VStack(alignment: .leading, spacing: 2) {
                Text(MetricAnalyticsStyle.shareText(report.goodShare))
                    .font(MetricAnalyticsStyle.fontHero)
                    .foregroundColor(MetricAnalyticsStyle.text)
                Text(AnyMetricsStrings.Metric.Value.good)
                    .font(MetricAnalyticsStyle.fontLabel)
                    .foregroundColor(MetricAnalyticsStyle.secondary)
            }
            .accessibilityElement(children: .combine)

            MetricAnalyticsChart(
                period: snapshot.period,
                domain: MetricAnalyticsStyle.barDomain(snapshot),
                dates: report.days.map(\.start),
                height: MetricAnalyticsStyle.statusHeight,
                showsYAxis: false,
                axisThrough: snapshot.domainEnd,
                value: { date in
                    switch report.days.first(where: { $0.start == date })?.state {
                    case .good:
                        return AnyMetricsStrings.Metric.Value.good
                    case .bad:
                        return AnyMetricsStrings.Metric.Value.bad
                    default:
                        return AnyMetricsStrings.Metric.Value.empty
                    }
                }
            ) { selected in
                ForEach(report.days) { day in
                    BarMark(
                        x: .value(AnyMetricsStrings.Metric.Analytics.day, day.start, unit: .day),
                        y: .value(AnyMetricsStrings.Metric.Value.good, 1)
                    )
                    .foregroundStyle(barColor(day, selected: selected))
                }
            }

            MetricAnalyticsStatsView(items: [
                (AnyMetricsStrings.Metric.Analytics.goodDays, "\(report.goodDays)"),
                (AnyMetricsStrings.Metric.Analytics.badDays, "\(report.badDays)"),
                (AnyMetricsStrings.Metric.Analytics.flips, "\(report.flips)"),
                (
                    AnyMetricsStrings.Metric.Analytics.streak,
                    AnyMetricsStrings.Metric.Analytics.dayCount("\(report.longestGoodStreak)")
                )
            ])

            if snapshot.recordedDays < snapshot.period.days {
                MetricAnalyticsFootnotesView(
                    recordedDays: snapshot.recordedDays,
                    periodDays: snapshot.period.days
                )
            }
        }
    }

    private func barColor(_ day: MetricStatusDay, selected: Date?) -> Color {
        let color = MetricAnalyticsStyle.statusColor(day.state)
        guard let selected else { return color }
        return day.start == selected ? color : color.opacity(0.35)
    }
}
