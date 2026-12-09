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
    private var showSignIn = false
    @State
    private var showTopUp = false
    @State
    private var pendingCommit = false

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
    private var canSaveWithoutPaywall: Bool {
        isPro || !MetricHistoryRetentionStore.requiresPro(dayValue)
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
                        title: canSaveWithoutPaywall
                            ? AnyMetricsStrings.Common.save
                            : AnyMetricsStrings.Profile.unlockPro
                    ) {
                        if canSaveWithoutPaywall {
                            commitIfAllowed()
                        } else {
                            beginUnlockFlow()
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
        .sheet(isPresented: $showSignIn, onDismiss: finishSignIn) {
            ProfileView(dismissOnSignIn: true)
        }
        .sheet(isPresented: $showTopUp, onDismiss: finishTopUp) {
            NavigationStack {
                TopUpView(
                    balance: session.account?.balance ?? 0,
                    paid: session.account?.paid ?? false,
                    mode: .subscription,
                    showsModePicker: false,
                    source: AnalyticsEvents.PaywallSource.historyRetention,
                    onPurchased: {
                        showTopUp = false
                    }
                )
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            ImpactHelper.impactButton()
                            showTopUp = false
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundColor(Constants.textColor)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(AnyMetricsStrings.Common.close)
                    }
                }
            }
        }
    }

    private var periodLabel: String {
        if isUnlimited {
            return AnyMetricsStrings.Metric.History.Retention.unlimited
        }
        return AnyMetricsStrings.Metric.History.Retention.days("\(dayValue)")
    }

    private func beginUnlockFlow() {
        pendingCommit = true
        guard session.isSignedIn else {
            AnalyticsEvents.proFeatureLockedTapped(feature: AnalyticsEvents.ProFeature.historyRetention)
            showSignIn = true
            return
        }
        guard isPro else {
            AnalyticsEvents.proFeatureLockedTapped(feature: AnalyticsEvents.ProFeature.historyRetention)
            showTopUp = true
            return
        }
        commitIfAllowed()
    }

    private func finishSignIn() {
        guard pendingCommit else { return }
        guard session.isSignedIn else {
            pendingCommit = false
            return
        }
        if isPro {
            commitIfAllowed()
        } else {
            showTopUp = true
        }
    }

    private func finishTopUp() {
        guard pendingCommit else { return }
        guard isPro else {
            pendingCommit = false
            return
        }
        commitIfAllowed()
    }

    private func commitIfAllowed() {
        if MetricHistoryRetentionStore.requiresPro(dayValue) {
            guard session.isSignedIn else {
                beginUnlockFlow()
                return
            }
            guard isPro else {
                pendingCommit = true
                AnalyticsEvents.proFeatureLockedTapped(feature: AnalyticsEvents.ProFeature.historyRetention)
                showTopUp = true
                return
            }
        }
        retention.save(days: dayValue, applyToAll: applyToAll, metricId: metricId)
        let ids = applyToAll ? allMetricIds() : [metricId]
        history.reapplyRetention(for: ids)
        pendingCommit = false
        onSaved()
        dismiss()
    }
}
