import UIKit
import VVSI
import AnyMetricsShared
@preconcurrency import Combine

extension MetricHistoryView {

    final class Interactor: ViewStateInteractorProtocol, InitialStateProtocol {

        typealias S = VState
        typealias A = VAction
        typealias N = VNotification

        /// Keep a little extra around selection so a quick second swipe is already warm.
        private static let cacheRadius = 2

        let notifications: PassthroughSubject<N, Never> = .init()
        let initialState: VState

        private let history: MetricHistoryStore
        private let images: MetricResultImageStore

        init(
            metric: Metric,
            history: MetricHistoryStore = MetricHistoryStore(),
            images: MetricResultImageStore = .shared
        ) {
            self.history = history
            self.images = images
            history.invalidateCache(for: metric.id)
            let summaries = history.daySummaries(for: metric.id)
            let selectedDay = max(summaries.count - 1, 0)
            let samplesByDay = Self.warmCache(
                around: selectedDay,
                radius: Self.cacheRadius,
                summaries: summaries,
                metricId: metric.id,
                history: history,
                existing: [:],
                images: images
            )
            initialState = VState(
                metric: metric,
                summaries: summaries,
                selectedDay: selectedDay,
                samplesByDay: samplesByDay
            )
        }

        @MainActor
        func execute(
            _ state: @escaping CurrentState<S>,
            _ action: VAction,
            _ updater: @escaping StateUpdater<S>
        ) {
            switch action {
            case .selectDay(let index):
                Task { @MainActor in
                    guard let current = await state() else { return }
                    guard current.summaries.indices.contains(index) else { return }

                    let cache = Self.warmCache(
                        around: index,
                        radius: Self.cacheRadius,
                        summaries: current.summaries,
                        metricId: current.metric.id,
                        history: history,
                        existing: current.samplesByDay,
                        images: images
                    )
                    await updater { state in
                        state.selectedDay = index
                        state.samplesByDay = cache
                    }
                }
            case .copySample(let sample):
                if let text = sample.copyText(
                    goodLabel: AnyMetricsStrings.Metric.Value.good,
                    badLabel: AnyMetricsStrings.Metric.Value.bad
                ) {
                    UIPasteboard.general.string = text
                } else if let path = sample.imagePath, let image = images.loadImage(relativePath: path) {
                    UIPasteboard.general.image = image
                } else {
                    UIPasteboard.general.string = AnyMetricsStrings.Metric.Value.error
                }
            case .clearHistory:
                Task { @MainActor in
                    guard let metric = await state()?.metric else { return }
                    history.clear(id: metric.id)
                    await replaceSummaries(for: metric.id, updater: updater)
                }
            case .reloadDays:
                Task { @MainActor in
                    guard let metric = await state()?.metric else { return }
                    await replaceSummaries(for: metric.id, updater: updater)
                }
            }
        }

        @MainActor
        private func replaceSummaries(
            for metricId: UUID,
            updater: @escaping StateUpdater<S>
        ) async {
            let summaries = history.daySummaries(for: metricId)
            let selectedDay = max(summaries.count - 1, 0)
            let cache = Self.warmCache(
                around: selectedDay,
                radius: Self.cacheRadius,
                summaries: summaries,
                metricId: metricId,
                history: history,
                existing: [:],
                images: images
            )
            await updater { state in
                state.summaries = summaries
                state.selectedDay = selectedDay
                state.samplesByDay = cache
            }
        }

        private static func warmCache(
            around index: Int,
            radius: Int,
            summaries: [MetricHistoryDaySummary],
            metricId: UUID,
            history: MetricHistoryStore,
            existing: [Int: [MetricHistorySample]],
            images: MetricResultImageStore
        ) -> [Int: [MetricHistorySample]] {
            guard !summaries.isEmpty else { return [:] }
            let lower = max(index - radius, 0)
            let upper = min(index + radius, summaries.count - 1)
            let missingStarts: [(Int, Date)] = (lower...upper).compactMap { day in
                if existing[day] != nil { return nil }
                return (day, summaries[day].start)
            }

            let loaded: [Int: [MetricHistorySample]]
            if missingStarts.isEmpty {
                loaded = [:]
            } else {
                loaded = history.samplesByDayIndex(
                    for: metricId,
                    days: Dictionary(uniqueKeysWithValues: missingStarts)
                )
            }

            var cache: [Int: [MetricHistorySample]] = [:]
            for day in lower...upper {
                if let kept = existing[day] {
                    cache[day] = kept
                } else {
                    cache[day] = loaded[day] ?? []
                }
            }

            let paths = cache.values.flatMap { $0.compactMap(\.imagePath) }
            images.prefetchImages(relativePaths: paths)
            return cache
        }
    }
}
