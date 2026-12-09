import SwiftUI
import AnyMetricsShared
import VVSI

struct MetricHistoryView: View {

    private enum Constants {
        static let tabSpacing: CGFloat = 8
        static let tabRowHeight: CGFloat = 56
        static let horizontalPadding: CGFloat = 16
        static let selectedFill = AnyMetricsAsset.Assets.baseText.swiftUIColor.opacity(0.12)
        static let textColor = AnyMetricsAsset.Assets.baseText.swiftUIColor
        static let tabAnimation = Animation.easeInOut(duration: 0.28)
        static let badgeInk = TopUpView.Constants.badgeInk
        static let badgeAccent = TopUpView.Constants.accent
    }

    @StateObject
    private var viewState: ViewState<Interactor>
    @State
    private var selectedDay: Int
    @State
    private var didPlaceInitialTab = false
    @State
    private var showRetentionSettings = false
    @State
    private var showAnalytics = false
    @State
    private var requestAnalyticsAccess = false
    @State
    private var hasWidget: Bool?

    @Environment(\.dismiss)
    private var dismiss

    private let history: MetricHistoryStore

    init(metric: Metric, history: MetricHistoryStore = MetricHistoryStore()) {
        self.history = history
        let interactor = Interactor(metric: metric, history: history)
        _viewState = StateObject(wrappedValue: ViewState(interactor))
        _selectedDay = State(initialValue: interactor.initialState.selectedDay)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if hasWidget == false {
                    MetricWidgetMissingNotice()
                        .padding(.horizontal, Constants.horizontalPadding)
                        .padding(.top, 8)
                        .padding(.bottom, 4)
                }
                dayTabs
                MetricHistoryDayPage(
                    samples: viewState.state.samplesByDay[selectedDay] ?? [],
                    metric: viewState.state.metric,
                    onCopy: { sample in
                        viewState.trigger(.copySample(sample))
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .navigationTitle(AnyMetricsStrings.Metric.History.title)
            .navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("history.root")
            .onAppear {
                refreshWidgetPresence()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AnyMetricsStrings.Common.close) {
                        dismiss()
                    }
                    .accessibilityIdentifier("history.close")
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button {
                        ImpactHelper.impactLight()
                        requestAnalyticsAccess = true
                    } label: {
                        Image(systemName: "chart.xyaxis.line")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(Constants.textColor)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(AnyMetricsStrings.Metric.Analytics.title)
                    .accessibilityIdentifier("history.analytics")

                    Menu {
                        Button {
                            ImpactHelper.impactLight()
                            showRetentionSettings = true
                        } label: {
                            Text(AnyMetricsStrings.Metric.History.settings)
                        }
                        Button(role: .destructive) {
                            ImpactHelper.impactLight()
                            viewState.trigger(.clearHistory)
                        } label: {
                            Text(AnyMetricsStrings.Metric.History.clear)
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(Constants.textColor)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(AnyMetricsStrings.Metric.Actions.menuTitle)
                    .accessibilityIdentifier("history.more")
                }
            }
        }
        .sheet(isPresented: $showAnalytics) {
            MetricAnalyticsView(metric: viewState.state.metric, history: history)
        }
        .onChange(of: showAnalytics) { presented in
            if presented {
                AnalyticsEvents.metricAnalyticsOpened()
            }
        }
        .requiresPro($requestAnalyticsAccess) {
            showAnalytics = true
        }
        .sheet(isPresented: $showRetentionSettings) {
            MetricHistoryRetentionSettingsView(
                metricId: viewState.state.metric.id,
                history: history,
                onSaved: {
                    viewState.trigger(.reloadDays)
                }
            )
        }
        .onChange(of: selectedDay) { index in
            guard viewState.state.selectedDay != index else { return }
            ImpactHelper.impactLight()
            viewState.trigger(.selectDay(index))
        }
        .onChange(of: viewState.state.selectedDay) { index in
            guard selectedDay != index else { return }
            selectedDay = index
        }
    }

    private func refreshWidgetPresence() {
        WidgetPresence.isEnabled(for: viewState.state.metric.id) { enabled in
            hasWidget = enabled
        }
    }

    private var dayTabs: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Constants.tabSpacing) {
                    ForEach(Array(viewState.state.summaries.enumerated()), id: \.element.id) { index, day in
                        Button {
                            guard selectedDay != index else { return }
                            selectedDay = index
                        } label: {
                            dayChipLabel(day, selected: selectedDay == index)
                        }
                        .buttonStyle(.plain)
                        .id(index)
                        .accessibilityAddTraits(selectedDay == index ? .isSelected : [])
                    }
                }
                .padding(.horizontal, Constants.horizontalPadding)
                .padding(.vertical, 8)
            }
            .frame(height: Constants.tabRowHeight)
            .onAppear {
                revealSelectedTab(proxy, animated: false)
            }
            .task {
                revealSelectedTab(proxy, animated: false)
                try? await Task.sleep(nanoseconds: 50_000_000)
                revealSelectedTab(proxy, animated: false)
                didPlaceInitialTab = true
            }
            .onChange(of: selectedDay) { _ in
                guard didPlaceInitialTab else { return }
                revealSelectedTab(proxy, animated: true)
            }
        }
    }

    private func dayChipLabel(_ day: MetricHistoryDaySummary, selected: Bool) -> some View {
        HStack(spacing: 6) {
            Text(dayTitle(day))
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .foregroundColor(Constants.textColor)
            if day.sampleCount > 0 {
                Text("\(day.sampleCount)")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(Constants.badgeInk)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(
                                LinearGradient(
                                    gradient: Constants.badgeAccent,
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                    )
                    .accessibilityLabel("\(day.sampleCount)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            Capsule()
                .fill(selected ? Constants.selectedFill : Color.clear)
        )
    }

    private func revealSelectedTab(_ proxy: ScrollViewProxy, animated: Bool) {
        let index = selectedDay
        guard viewState.state.summaries.indices.contains(index) else { return }
        if animated {
            withAnimation(Constants.tabAnimation) {
                proxy.scrollTo(index, anchor: .center)
            }
        } else {
            proxy.scrollTo(index, anchor: .center)
        }
    }

    private func dayTitle(_ day: MetricHistoryDaySummary) -> String {
        if Calendar.current.isDateInToday(day.start) {
            return AnyMetricsStrings.Metric.History.today
        }
        return Self.dayFormatter.string(from: day.start)
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EE d")
        return formatter
    }()
}

// MARK: - Day page

private struct MetricHistoryDayPage: View {

    private enum Constants {
        static let widgetSide: CGFloat = 220
        static let horizontalPadding: CGFloat = 16
        static let sampleSpacing: CGFloat = 28
        static let secondaryText = AnyMetricsAsset.Assets.secondaryText.swiftUIColor
    }

    let samples: [MetricHistorySample]
    let metric: Metric
    let onCopy: (MetricHistorySample) -> Void

    var body: some View {
        Group {
            if samples.isEmpty {
                Text(AnyMetricsStrings.Metric.History.empty)
                    .font(.body)
                    .foregroundColor(Constants.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Constants.horizontalPadding)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: Constants.sampleSpacing) {
                        ForEach(samples.reversed()) { sample in
                            sampleCard(sample)
                        }
                    }
                    .padding(.top, 20)
                    .padding(.bottom, 32)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func sampleCard(_ sample: MetricHistorySample) -> some View {
        VStack(spacing: 12) {
            MetricContentView(
                metric: sample.previewMetric(from: metric)
            )
            .frame(width: Constants.widgetSide, height: Constants.widgetSide)

            HStack(spacing: 8) {
                Text(Self.timeFormatter.string(from: sample.at))
                    .font(.subheadline)
                    .foregroundColor(Constants.secondaryText)

                Spacer(minLength: 8)

                Button {
                    ImpactHelper.impactLight()
                    onCopy(sample)
                } label: {
                    Text(AnyMetricsStrings.Metric.History.copy)
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AnyMetricsStrings.Metric.Actions.copyValue)
            }
            .padding(.horizontal, Constants.horizontalPadding)
            .frame(maxWidth: Constants.widgetSide)
        }
        .frame(maxWidth: .infinity)
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter
    }()
}
