import Foundation
import VVSI
import AnyMetricsShared

extension MetricAnalyticsView {

    struct VState: StateProtocol {
        var metric: Metric
        var period: MetricAnalyticsPeriod
        var snapshot: MetricAnalyticsSnapshot
    }

    enum VAction: ActionProtocol {
        case selectPeriod(MetricAnalyticsPeriod)
    }

    enum VNotification: NotificationProtocol {}
}
