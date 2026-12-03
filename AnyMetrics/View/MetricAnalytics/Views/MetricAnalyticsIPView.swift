import SwiftUI
import Charts
import AnyMetricsShared

struct MetricAnalyticsIPView: View {
    let snapshot: MetricAnalyticsSnapshot
    let report: MetricIPReport

    var body: some View {
        VStack(alignment: .leading, spacing: MetricAnalyticsStyle.sectionSpacing) {
            VStack(alignment: .leading, spacing: 2) {
                Text(report.current)
                    .font(MetricAnalyticsStyle.fontHero)
                    .foregroundColor(MetricAnalyticsStyle.text)
                    .minimumScaleFactor(0.5)
                    .lineLimit(2)
                Text(AnyMetricsStrings.Metric.Analytics.current)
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
                    report.days.first(where: { $0.start == date })?.value
                        ?? AnyMetricsStrings.Metric.Value.empty
                }
            ) { selected in
                ForEach(report.days) { day in
                    BarMark(
                        x: .value(AnyMetricsStrings.Metric.Analytics.day, day.start, unit: .day),
                        y: .value(AnyMetricsStrings.Metric.Analytics.readings, day.value == nil ? 0 : 1)
                    )
                    .foregroundStyle(barColor(day, selected: selected))
                }
            }

            MetricAnalyticsStatsView(items: [
                (AnyMetricsStrings.Metric.Analytics.uniqueAddresses, "\(report.distinctCount)"),
                (AnyMetricsStrings.Metric.Analytics.changes, "\(report.changes)"),
                (AnyMetricsStrings.Metric.Analytics.readings, "\(report.ranked.reduce(0) { $0 + $1.count })")
            ])

            if !report.ranked.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(AnyMetricsStrings.Metric.Analytics.addresses)
                        .font(MetricAnalyticsStyle.fontSection)
                        .foregroundColor(MetricAnalyticsStyle.text)
                    MetricAnalyticsCard(padding: 0) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(report.ranked.enumerated()), id: \.element.id) { offset, item in
                                if offset > 0 {
                                    Divider()
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.address)
                                        .font(MetricAnalyticsStyle.fontBody)
                                        .foregroundColor(MetricAnalyticsStyle.text)
                                        .textSelection(.enabled)
                                    if item.count > 1 {
                                        Text("×\(item.count)")
                                            .font(MetricAnalyticsStyle.fontLabel)
                                            .foregroundColor(MetricAnalyticsStyle.secondary)
                                    }
                                }
                                .padding(.vertical, 12)
                            }
                        }
                        .padding(.horizontal, MetricAnalyticsStyle.padding)
                    }
                }
            }

            MetricAnalyticsFootnotesView(
                recordedDays: snapshot.recordedDays,
                periodDays: snapshot.period.days,
                showsNumericNote: true
            )
        }
    }

    private func barColor(_ day: MetricCategoricalDay, selected: Date?) -> Color {
        let color: Color = day.value == nil
            ? MetricAnalyticsStyle.secondary.opacity(0.25)
            : (day.observed ? MetricAnalyticsStyle.line : MetricAnalyticsStyle.line.opacity(0.45))
        guard let selected else { return color }
        return day.start == selected ? color : color.opacity(0.35)
    }
}
