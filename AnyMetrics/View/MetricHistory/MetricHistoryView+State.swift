import Foundation
import VVSI
import AnyMetricsShared

extension MetricHistoryView {

    struct VState: StateProtocol {
        var metric: Metric
        /// Lightweight day chips for the whole retention window.
        var summaries: [MetricHistoryDaySummary] = []
        var selectedDay: Int = 0
        /// Sample payloads for `selectedDay ± cacheRadius` only.
        var samplesByDay: [Int: [MetricHistorySample]] = [:]
    }

    enum VAction: ActionProtocol {
        case selectDay(Int)
        case copySample(MetricHistorySample)
        case clearHistory
        case reloadDays
    }

    enum VNotification: NotificationProtocol {}
}
