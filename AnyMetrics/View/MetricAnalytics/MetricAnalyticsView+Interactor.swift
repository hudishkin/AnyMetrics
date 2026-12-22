import Foundation
import VVSI
import AnyMetricsShared
@preconcurrency import Combine

extension MetricAnalyticsView {

    final class Interactor: ViewStateInteractorProtocol, InitialStateProtocol {

        typealias S = VState
        typealias A = VAction
        typealias N = VNotification

        let notifications: PassthroughSubject<N, Never> = .init()
        let initialState: VState

        private let history: MetricHistoryStore

        init(
            metric: Metric,
            history: MetricHistoryStore = MetricHistoryStore(),
            period: MetricAnalyticsPeriod = .week
        ) {
            self.history = history
            initialState = VState(
                metric: metric,
                period: period,
                snapshot: Self.snapshot(metric: metric, history: history, period: period)
            )
        }

        @MainActor
        func execute(
            _ state: @escaping CurrentState<S>,
            _ action: VAction,
            _ updater: @escaping StateUpdater<S>
        ) {
            switch action {
            case .selectPeriod(let period):
                Task { @MainActor in
                    guard let current = await state() else { return }
                    guard current.period != period else { return }
                    let snapshot = Self.snapshot(metric: current.metric, history: history, period: period)
                    await updater { state in
                        state.period = period
                        state.snapshot = snapshot
                    }
                }
            }
        }

        private static func snapshot(
            metric: Metric,
            history: MetricHistoryStore,
            period: MetricAnalyticsPeriod
        ) -> MetricAnalyticsSnapshot {
            history.invalidateCache(for: metric.id)
            let samples = history.days(for: metric.id).flatMap(\.samples)
            return MetricAnalytics.build(
                samples: samples,
                period: period,
                valueKind: metric.valueKind
            )
        }
    }
}
