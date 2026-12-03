import SwiftUI
import Charts
import AnyMetricsShared

/// Swift Charts plot with a finger scrubber. The finger picks the nearest day and the value
/// updates while the touch is down, instead of waiting for the scroll view.
struct MetricAnalyticsChart<Content: ChartContent>: View {
    let period: MetricAnalyticsPeriod
    let domain: ClosedRange<Date>
    let dates: [Date]
    var height: CGFloat = MetricAnalyticsStyle.chartHeight
    var showsYAxis = true
    var yDomain: ClosedRange<Double>?
    /// Last day that should keep an axis label. Bar domains extend a day past this.
    var axisThrough: Date? = nil
    let value: (Date) -> String
    @ChartContentBuilder let marks: (Date?) -> Content

    @State
    private var selected: Date?

    var body: some View {
        let active = selected ?? dates.last
        MetricAnalyticsCard(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                if let active {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(MetricAnalyticsStyle.dayText(active))
                            .font(MetricAnalyticsStyle.fontLabel)
                            .foregroundColor(MetricAnalyticsStyle.secondary)
                        Spacer(minLength: 8)
                        Text(value(active))
                            .font(MetricAnalyticsStyle.fontValue)
                            .foregroundColor(MetricAnalyticsStyle.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(minHeight: 22)
                    .accessibilityElement(children: .combine)
                }

                plot
            }
        }
        .onAppear {
            if selected == nil {
                selected = dates.last
            }
        }
        .onChange(of: dates) { newDates in
            selected = newDates.last
        }
    }

    private var plot: some View {
        let chart = Chart {
            marks(selected)
            if let selected {
                RuleMark(x: .value(AnyMetricsStrings.Metric.Analytics.day, selected, unit: .day))
                    .foregroundStyle(MetricAnalyticsStyle.text.opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: domain)
        .chartXAxis { MetricAnalyticsStyle.xAxis(period, through: axisThrough) }
        .frame(height: height)
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(Color.clear)
                    .contentShape(Rectangle())
                    .highPriorityGesture(drag(proxy: proxy, geo: geo))
            }
        }

        return Group {
            if let yDomain {
                chart
                    .chartYScale(domain: yDomain)
                    .analyticsYAxis(shows: showsYAxis)
            } else {
                chart.analyticsYAxis(shows: showsYAxis)
            }
        }
    }

    private func drag(proxy: ChartProxy, geo: GeometryProxy) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let frame = geo[proxy.plotAreaFrame]
                let x = value.location.x - frame.origin.x
                guard x >= 0, x <= frame.width else { return }
                guard let raw: Date = proxy.value(atX: x),
                      let nearest = Self.nearest(raw, in: dates) else { return }
                guard nearest != selected else { return }
                selected = nearest
                ImpactHelper.selection()
            }
    }

    private static func nearest(_ date: Date, in dates: [Date]) -> Date? {
        dates.min { abs($0.timeIntervalSince(date)) < abs($1.timeIntervalSince(date)) }
    }
}

private extension View {
    @ViewBuilder
    func analyticsYAxis(shows: Bool) -> some View {
        if shows {
            chartYAxis {
                AxisMarks { _ in
                    AxisGridLine()
                    AxisValueLabel()
                        .font(MetricAnalyticsStyle.fontAxis)
                }
            }
        } else {
            chartYAxis(.hidden)
        }
    }
}
