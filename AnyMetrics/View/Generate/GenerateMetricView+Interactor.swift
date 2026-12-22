import Combine
import Foundation
import VVSI

extension GenerateMetricView {

    final class Interactor: ViewStateInteractorProtocol, InitialStateProtocol {
        typealias S = VState
        typealias A = VAction
        typealias N = VNotification

        let notifications: PassthroughSubject<N, Never> = .init()
        let initialState: VState
        private let jobs: GenerationJobService
        private let refreshAccount: @MainActor () async -> Void
        private var busy = false

        @MainActor
        init(
            jobID: UUID? = nil,
            sourceMetric: BuilderAPI.MetricInput? = nil,
            jobs: GenerationJobService,
            refreshAccount: @escaping @MainActor () async -> Void = { await AuthSession.shared.refreshAccount() }
        ) {
            self.jobs = jobs
            self.refreshAccount = refreshAccount
            initialState = VState(
                jobID: jobID,
                examples: [
                    ExamplePrompt(id: "people-in-space", emoji: "👨‍🚀", title: AnyMetricsStrings.Generate.Example.peopleInSpace),
                    ExamplePrompt(id: "iss", emoji: "🛰️", title: AnyMetricsStrings.Generate.Example.iss),
                    ExamplePrompt(id: "bitcoin", emoji: "🪙", title: AnyMetricsStrings.Generate.Example.bitcoin),
                    ExamplePrompt(id: "dollar", emoji: "💵", title: AnyMetricsStrings.Generate.Example.dollar),
                    ExamplePrompt(id: "apple", emoji: "🍎", title: AnyMetricsStrings.Generate.Example.apple),
                    ExamplePrompt(id: "spacex", emoji: "🚀", title: AnyMetricsStrings.Generate.Example.spacex),
                    ExamplePrompt(id: "fear-greed", emoji: "😱", title: AnyMetricsStrings.Generate.Example.fearGreed),
                    ExamplePrompt(id: "moon", emoji: "🌙", title: AnyMetricsStrings.Generate.Example.moon),
                    ExamplePrompt(id: "weather", emoji: "🌤️", title: AnyMetricsStrings.Generate.Example.weather),
                    ExamplePrompt(id: "gold", emoji: "🥇", title: AnyMetricsStrings.Generate.Example.gold)
                ],
                sourceMetric: sourceMetric
            )
        }

        @MainActor
        func execute(
            _ state: @escaping CurrentState<S>,
            _ action: VAction,
            _ updater: @escaping StateUpdater<S>
        ) {
            switch action {
            case .clearError:
                Task { await updater { $0.generationError = nil } }
            case .setSourceMetric(let metric):
                Task { await updater { $0.sourceMetric = metric } }
            case .send(let text, let jobID):
                // Gate synchronously, before VVSI delivers the first state update.
                guard !busy else { return }
                busy = true
                Task { @MainActor in
                    defer { busy = false }
                    guard let current = await state(), current.jobID == jobID else { return }
                    if let jobID, jobs.record(jobID: jobID)?.status != .needsInput { return }
                    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    guard text.count <= GenerationJobService.maximumPromptLength else {
                        await updater { $0.generationError = AnyMetricsStrings.Generate.promptTooLong }
                        return
                    }
                    let isEdit = current.sourceMetric != nil
                    AnalyticsEvents.generatePromptSubmitted(
                        isEdit: isEdit, isFollowup: jobID != nil, promptLength: text.count
                    )
                    let previous = current.lines(for: jobID.flatMap { jobs.record(jobID: $0) })
                    await updater {
                        $0.activity = .submitting
                        $0.userLines = jobID == nil ? [text] : previous + [text]
                        $0.generationError = nil
                    }
                    if let jobID {
                        AnalyticsEvents.generateAnswerSent(promptLength: text.count, isEdit: isEdit)
                        do {
                            try await jobs.answer(jobID: jobID, text: text)
                            await updater { $0.activity = .idle }
                            notifications.send(.submitted)
                        } catch {
                            await updater {
                                $0.activity = .idle
                                $0.userLines = previous
                                $0.generationError = Self.message(for: error)
                            }
                        }
                        return
                    }
                    await start(text, current: current, updater: updater)
                }
            case .cancel:
                guard !busy else { return }
                busy = true
                Task { @MainActor in
                    defer { busy = false }
                    guard let jobID = await state()?.jobID else { return }
                    await updater {
                        $0.activity = .cancelling
                        $0.generationError = nil
                    }
                    do {
                        let record = try await jobs.cancel(jobID: jobID)
                        guard record.status == .cancelled else {
                            await updater { $0.activity = .idle }
                            return
                        }
                        await updater { $0 = VState(examples: $0.examples) }
                        notifications.send(.cancelled)
                    } catch {
                        await updater {
                            $0.activity = .idle
                            $0.generationError = Self.message(for: error)
                        }
                    }
                }
            case .reset(let keepingSource):
                guard !busy else { return }
                Task {
                    await updater {
                        $0 = VState(examples: $0.examples, sourceMetric: keepingSource ? $0.sourceMetric : nil)
                    }
                }
            }
        }

        @MainActor
        private func start(_ text: String, current: VState, updater: @escaping StateUpdater<S>) async {
            #if DEBUG
            let simulation = DevSettings.simulateGeneration
            #else
            let simulation = false
            #endif
            do {
                let record = try await jobs.start(
                    prompt: text,
                    locale: Locale.preferredLanguages.first ?? "ru-RU",
                    sourceMetric: current.sourceMetric,
                    simulation: simulation,
                    idempotencyKey: current.idempotencyKey
                )
                await updater {
                    $0.jobID = record.jobId
                    $0.activity = .idle
                }
                notifications.send(.submitted)
            } catch let error as BuilderAPI.ClientError where error.failure?.code == "PAYMENT_REQUIRED" {
                AnalyticsEvents.generateBlockedNoCredits(
                    balance: error.failure?.balance, required: error.failure?.required
                )
                await updater {
                    $0.activity = .idle
                    $0.userLines = []
                }
                notifications.send(.paymentRequired(text))
            } catch {
                let kept = jobs.jobs.contains {
                    $0.idempotencyKey == current.idempotencyKey && $0.jobId == nil
                }
                await updater {
                    $0.activity = .idle
                    $0.generationError = Self.message(for: error)
                    if !kept { $0.userLines = [] }
                }
                return
            }
            // Balance reads must never block a quick clarification or cancellation.
            Task { await refreshAccount() }
        }

        private static func message(for error: Error) -> String {
            if case GenerationJobError.promptTooLong = error {
                return AnyMetricsStrings.Generate.promptTooLong
            }
            if let client = error as? BuilderAPI.ClientError {
                if let text = client.failure?.message, !text.isEmpty {
                    return text
                }
                switch client {
                case .missingSession:
                    return AnyMetricsStrings.Generate.signInRequired
                case .status(let code, _):
                    return AnyMetricsStrings.Error.httpStatus(code)
                case .transport(let urlError):
                    return ErrorMessageFormatter.message(for: urlError as Error)
                case .invalidResponse:
                    return AnyMetricsStrings.Error.invalidResponse
                }
            }
            return ErrorMessageFormatter.message(for: error)
        }
    }
}
