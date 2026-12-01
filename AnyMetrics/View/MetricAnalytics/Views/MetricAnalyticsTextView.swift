import SwiftUI
import AnyMetricsShared

struct MetricAnalyticsTextView: View {
    let snapshot: MetricAnalyticsSnapshot
    let report: MetricTextReport

    var body: some View {
        VStack(alignment: .leading, spacing: MetricAnalyticsStyle.sectionSpacing) {
            MetricAnalyticsStatsView(items: [
                (AnyMetricsStrings.Metric.Analytics.phrases, "\(report.distinctCount)"),
                (AnyMetricsStrings.Metric.Analytics.readings, "\(report.sampleCount)")
            ])

            if report.classified {
                ForEach(MetricPhraseKind.allCases, id: \.self) { kind in
                    let phrases = report.ranked.filter { $0.kind == kind }
                    if !phrases.isEmpty {
                        section(MetricAnalyticsStyle.kindTitle(kind), phrases: phrases)
                    }
                }
            } else {
                section(nil, phrases: report.ranked)
                Text(AnyMetricsStrings.Metric.Analytics.unsorted)
                    .font(MetricAnalyticsStyle.fontFootnote)
                    .foregroundColor(MetricAnalyticsStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if snapshot.recordedDays < snapshot.period.days {
                MetricAnalyticsFootnotesView(
                    recordedDays: snapshot.recordedDays,
                    periodDays: snapshot.period.days
                )
            }
        }
    }

    private func section(_ title: String?, phrases: [MetricRankedPhrase]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(MetricAnalyticsStyle.fontSection)
                    .foregroundColor(MetricAnalyticsStyle.text)
            }
            MetricAnalyticsCard(padding: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(phrases.enumerated()), id: \.element.id) { offset, phrase in
                        if offset > 0 {
                            Divider()
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(phrase.text)
                                .font(MetricAnalyticsStyle.fontBody)
                                .foregroundColor(MetricAnalyticsStyle.text)
                                .fixedSize(horizontal: false, vertical: true)
                            if phrase.count > 1 {
                                Text("×\(phrase.count)")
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
}
