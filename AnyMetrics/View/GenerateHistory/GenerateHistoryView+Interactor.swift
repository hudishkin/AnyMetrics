import Combine
import Foundation
import VVSI

extension GenerateHistoryView {

    final class Interactor: ViewStateInteractorProtocol, InitialStateProtocol {

        typealias S = VState
        typealias A = VAction
        typealias N = VNotification

        static let pageSize = 30

        let notifications: PassthroughSubject<N, Never> = .init()
        var initialState: VState = .init()

        private var generation = 0
        private let jobs: GenerationJobService

        init(jobs: GenerationJobService = .shared) {
            self.jobs = jobs
        }

        @MainActor
        func execute(
            _ state: @escaping CurrentState<S>,
            _ action: VAction,
            _ updater: @escaping StateUpdater<S>
        ) {
            switch action {
            case .load:
                Task { await self.load(updater: updater) }
            case .refresh:
                Task { await self.refresh(updater: updater) }
            case .loadMore:
                Task { await self.loadMore(state: state, updater: updater) }
            }
        }

        @MainActor
        private func load(updater: @escaping StateUpdater<S>) async {
            let token = nextGeneration()
            await updater {
                $0.isLoading = true
                $0.loadFailed = false
            }
            do {
                let records = try await jobs.syncHistory()
                guard isCurrent(token) else { return }
                await apply(records, resetVisible: true, updater: updater) {
                    $0.isLoading = false
                    $0.isRefreshing = false
                    $0.loadFailed = false
                }
            } catch {
                guard isCurrent(token) else { return }
                let cached = jobs.jobs.filter { $0.jobId != nil }
                await apply(cached, resetVisible: true, updater: updater) {
                    $0.isLoading = false
                    $0.isRefreshing = false
                    $0.loadFailed = cached.isEmpty
                }
                if cached.isEmpty {
                    notifications.send(.error(Self.message(for: error)))
                }
            }
        }

        @MainActor
        private func refresh(updater: @escaping StateUpdater<S>) async {
            let token = nextGeneration()
            await updater {
                $0.isRefreshing = true
                $0.loadFailed = false
            }
            do {
                let records = try await jobs.syncHistory()
                guard isCurrent(token) else { return }
                await apply(records, resetVisible: false, updater: updater) {
                    $0.isLoading = false
                    $0.isRefreshing = false
                    $0.loadFailed = false
                }
            } catch {
                guard isCurrent(token) else { return }
                await updater {
                    $0.isRefreshing = false
                }
                notifications.send(.error(Self.message(for: error)))
            }
        }

        @MainActor
        private func loadMore(
            state: @escaping CurrentState<S>,
            updater: @escaping StateUpdater<S>
        ) async {
            guard let current = await state() else { return }
            guard current.hasMore, !current.isLoading, !current.isLoadingMore else { return }
            await updater {
                $0.isLoadingMore = true
            }
            await updater {
                $0.visibleCount = min($0.visibleCount + Self.pageSize, $0.items.count)
                $0.isLoadingMore = false
            }
        }

        @MainActor
        private func apply(
            _ records: [GenerationJobRecord],
            resetVisible: Bool,
            updater: @escaping StateUpdater<S>,
            finish: @escaping (inout VState) -> Void
        ) async {
            let items = Self.items(from: records)
            await updater { state in
                state.items = items
                if resetVisible || state.visibleCount == 0 {
                    state.visibleCount = min(Self.pageSize, items.count)
                } else {
                    state.visibleCount = min(max(state.visibleCount, Self.pageSize), items.count)
                }
                finish(&state)
            }
        }

        private static func items(from records: [GenerationJobRecord]) -> [Item] {
            records
                .compactMap { record -> Item? in
                    guard let jobID = record.jobId, let status = record.status else { return nil }
                    let needsAuth = record.job.map(GeneratedMetricAdapter.needsAuthorization) ?? false
                    return Item(
                        id: jobID,
                        prompt: record.prompt,
                        status: status,
                        createdAt: record.createdAt,
                        detail: detail(record, needsAuthorization: needsAuth),
                        needsAuthorization: needsAuth
                    )
                }
                .sorted { $0.createdAt > $1.createdAt }
        }

        private static func detail(
            _ record: GenerationJobRecord,
            needsAuthorization: Bool
        ) -> String? {
            let style = StatusStyle(record.status, needsAuthorization: needsAuthorization)
            if needsAuthorization {
                return record.job?.draft?.metric.title ?? style.title
            }
            switch record.status {
            case .completed:
                return record.job?.result?.metric.title ?? style.title
            case .failed:
                if let credits = record.refundedCredits {
                    return AnyMetricsStrings.Generate.refund(GenerationCountLabel.text(credits))
                }
                let message = record.job?.error?.message ?? record.failure
                if let message, !message.isEmpty { return message }
                return style.title
            case .queued, .running, .needsInput, .cancelled, .none:
                return style.title
            }
        }

        private func nextGeneration() -> Int {
            generation += 1
            return generation
        }

        private func isCurrent(_ token: Int) -> Bool {
            token == generation
        }

        private static func message(for error: Error) -> String {
            if let error = error as? BuilderAPI.ClientError {
                if let message = error.failure?.message, !message.isEmpty {
                    return message
                }
                if case .transport(let urlError) = error {
                    return ErrorMessageFormatter.message(for: urlError as Error)
                }
            }
            return ErrorMessageFormatter.message(for: error)
        }
    }
}
