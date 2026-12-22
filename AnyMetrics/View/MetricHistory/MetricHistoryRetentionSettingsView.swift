import SwiftUI
import AnyMetricsShared

struct MetricHistoryRetentionSettingsView: View {

    private enum Constants {
        static let horizontalPadding: CGFloat = 16
        static let textColor = AnyMetricsAsset.Assets.baseText.swiftUIColor
        static let secondaryText = AnyMetricsAsset.Assets.secondaryText.swiftUIColor
        static let minDays = Double(MetricHistoryRetentionStore.minDays)
        static let maxDays = Double(MetricHistoryRetentionStore.unlimitedSentinel)
    }

    let metricId: UUID
    let history: MetricHistoryStore
    var retention: MetricHistoryRetentionStore = .shared
    var allMetricIds: () -> [UUID] = {
        Array(DI.shared.metricStore.metrics.keys) + Array(DI.shared.personalMetricStore.metrics.keys)
    }
    var onSaved: () -> Void = {}

    @Environment(\.dismiss)
    private var dismiss
    @ObservedObject
    private var session = AuthSession.shared

    @State
    private var days: Double
    @State
    private var applyToAll: Bool
    @State
    private var requestProAccess = false

    init(
        metricId: UUID,
        history: MetricHistoryStore,
        retention: MetricHistoryRetentionStore = .shared,
        allMetricIds: @escaping () -> [UUID] = {
            Array(DI.shared.metricStore.metrics.keys) + Array(DI.shared.personalMetricStore.metrics.keys)
        },
        onSaved: @escaping () -> Void = {}
    ) {
        self.metricId = metricId
        self.history = history
        self.retention = retention
        self.allMetricIds = allMetricIds
        self.onSaved = onSaved
        _days = State(initialValue: Double(retention.storedDays(for: metricId)))
        _applyToAll = State(initialValue: retention.applyToAll)
    }

    private var dayValue: Int {
        Int(days.rounded())
    }

    private var isUnlimited: Bool {
        MetricHistoryRetentionStore.isUnlimited(dayValue)
    }

    private var isPro: Bool {
        session.account?.subscription.pro == true
    }

    /// Free tier is 7 days; longer retention needs Pro. Signed-in Pro always gets Save.
    private var showsSaveButton: Bool {
        isPro || !MetricHistoryRetentionStore.requiresPro(dayValue) || (session.hasSession && session.account == nil)
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(AnyMetricsStrings.Metric.History.Retention.period)
                                .foregroundColor(Constants.textColor)
                            Spacer()
                            Text(periodLabel)
                                .foregroundColor(Constants.secondaryText)
                                .accessibilityLabel(periodLabel)
                        }
                        Slider(
                            value: $days,
                            in: Constants.minDays...Constants.maxDays,
                            step: 1
                        )
                        .tint(Constants.textColor)
                    }
                    .padding(.vertical, 4)

                    Toggle(isOn: $applyToAll) {
                        Text(AnyMetricsStrings.Metric.History.Retention.applyAll)
                            .foregroundColor(Constants.textColor)
                    }
                } footer: {
                    Text(AnyMetricsStrings.Metric.History.Retention.applyAllFooter)
                }

                Section {
                    PrimaryActionButton(
                        title: showsSaveButton
                            ? AnyMetricsStrings.Common.save
                            : AnyMetricsStrings.Profile.unlockPro
                    ) {
                        if MetricHistoryRetentionStore.requiresPro(dayValue) {
                            requestProAccess = true
                        } else {
                            commit()
                        }
                    }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowBackground(Color.clear)
            }
            .navigationTitle(AnyMetricsStrings.Metric.History.Retention.title)
            .navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("history.retention")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AnyMetricsStrings.Common.close) {
                        dismiss()
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .requiresPro($requestProAccess, source: AnalyticsEvents.PaywallSource.historyRetention) {
            commit()
        }
    }

    private var periodLabel: String {
        if isUnlimited {
            return AnyMetricsStrings.Metric.History.Retention.unlimited
        }
        return AnyMetricsStrings.Metric.History.Retention.days("\(dayValue)")
    }

    private func commit() {
        retention.save(days: dayValue, applyToAll: applyToAll, metricId: metricId)
        let ids = applyToAll ? allMetricIds() : [metricId]
        history.reapplyRetention(for: ids)
        onSaved()
        dismiss()
    }
}
