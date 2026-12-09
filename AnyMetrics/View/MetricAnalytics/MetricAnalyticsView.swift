import SwiftUI
import AnyMetricsShared
import VVSI

struct MetricAnalyticsView: View {

    @StateObject
    private var viewState: ViewState<Interactor>
    /// Picker writes the selection immediately. The interactor stores the same period.
    @State
    private var period: MetricAnalyticsPeriod
    @State
    private var hasWidget: Bool?

    @Environment(\.dismiss)
    private var dismiss

    init(
        metric: Metric,
        history: MetricHistoryStore = MetricHistoryStore(),
        period: MetricAnalyticsPeriod = .week
    ) {
        let interactor = Interactor(metric: metric, history: history, period: period)
        _viewState = StateObject(wrappedValue: ViewState(interactor))
        _period = State(initialValue: period)
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker(AnyMetricsStrings.Metric.Analytics.periodLabel, selection: $period) {
                    Text(AnyMetricsStrings.Metric.Analytics.Period.week).tag(MetricAnalyticsPeriod.week)
                    Text(AnyMetricsStrings.Metric.Analytics.Period.month).tag(MetricAnalyticsPeriod.month)
                    Text(AnyMetricsStrings.Metric.Analytics.Period.quarter).tag(MetricAnalyticsPeriod.quarter)
                    Text(AnyMetricsStrings.Metric.Analytics.Period.year).tag(MetricAnalyticsPeriod.year)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, MetricAnalyticsStyle.padding)
                .padding(.top, 12)
                .padding(.bottom, 12)

                ScrollView {
                    VStack(alignment: .leading, spacing: MetricAnalyticsStyle.sectionSpacing) {
                        Text(viewState.state.metric.title)
                            .font(MetricAnalyticsStyle.fontTitle)
                            .foregroundColor(MetricAnalyticsStyle.text)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if hasWidget == false {
                            MetricWidgetMissingNotice()
                        }

                        report
                    }
                    .padding(.horizontal, MetricAnalyticsStyle.padding)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle(AnyMetricsStrings.Metric.Analytics.title)
            .navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("analytics.root")
            .onAppear {
                refreshWidgetPresence()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AnyMetricsStrings.Common.close) {
                        dismiss()
                    }
                    .accessibilityIdentifier("analytics.close")
                }
            }
        }
        .navigationViewStyle(.stack)
        .onChange(of: period) { newPeriod in
            guard newPeriod != viewState.state.period else { return }
            ImpactHelper.impactLight()
            viewState.trigger(.selectPeriod(newPeriod))
        }
    }

    private func refreshWidgetPresence() {
        WidgetPresence.isEnabled(for: viewState.state.metric.id) { enabled in
            hasWidget = enabled
        }
    }

    @ViewBuilder
    private var report: some View {
        let snapshot = viewState.state.snapshot
        switch snapshot.content {
        case .empty:
            Text(AnyMetricsStrings.Metric.Analytics.empty)
                .font(MetricAnalyticsStyle.fontBody)
                .foregroundColor(MetricAnalyticsStyle.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
        case .numeric(let report):
            MetricAnalyticsNumericView(metric: viewState.state.metric, snapshot: snapshot, report: report)
        case .status(let report):
            MetricAnalyticsStatusView(snapshot: snapshot, report: report)
        case .text(let report):
            MetricAnalyticsTextView(snapshot: snapshot, report: report)
        case .image(let report):
            MetricAnalyticsImageView(snapshot: snapshot, report: report)
        case .ip(let report):
            MetricAnalyticsIPView(snapshot: snapshot, report: report)
        }
    }
}

#if DEBUG
#Preview {
    AnalyticsPreview.view()
}

private enum AnalyticsPreview {
    static func view() -> MetricAnalyticsView {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnyMetricsAnalyticsPreview", isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
        let history = MetricHistoryStore(retentionDays: 365, directoryURL: directory)
        let id = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let values = [8, 9, 9, 12, 11, 15, 14, 18, 17, 21]
        for (offset, value) in values.enumerated() {
            let day = calendar.date(byAdding: .day, value: offset - (values.count - 1), to: today)!
            let stored = Metric(
                id: id,
                title: "Stars",
                measure: "",
                type: .json,
                result: "\(value)",
                updated: day.addingTimeInterval(12 * 60 * 60)
            )
            history.recordIfChanged(stored, now: Date(), calendar: calendar)
        }
        let metric = Metric(id: id, title: "Stars", measure: "", type: .json, result: "21", updated: Date())
        return MetricAnalyticsView(metric: metric, history: history)
    }
}
#endif
