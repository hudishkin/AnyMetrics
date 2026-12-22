import VVSI
import AnyMetricsShared
import Foundation

extension MainView {

    struct VState: StateProtocol {
        var metrics: Metrics = [:]
        var personalMetrics: Metrics = [:]
    }

    enum VAction: ActionProtocol {
        case onAppear
        case addOnboardingWidget(Metric)
        // case openSheet(ActiveSheet)
        case addMetric(Metric)
        case addMetricAndRefresh(Metric)
        case addPersonalMetricAndRefresh(Metric)
        case saveMetricForm(Metric, themeOnly: Bool = false)
        case removeMetric(UUID)
        case deletePersonalMetric(UUID)
        case migratePersonalCatalog
        case refreshMetric(UUID)
        case duplicateMetric(Metric)
        case refreshAllMetrics
        case syncMetrics
    }

    enum VNotification: NotificationProtocol {
        case error(String)
        case showWidgetInstructions(Metric, offerSecondMetric: Bool)
        case askReview
        case reviewAfterSuccessfulRefresh
    }
}
