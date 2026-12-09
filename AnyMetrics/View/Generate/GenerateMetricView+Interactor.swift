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
        /// Drops a keystroke that lands after Send or Try again.
        private var draftEpoch = 0

        init(
            jobID: UUID? = nil,
            prompt: String? = nil,
            answers: [String] = [],
            sourceMetric: BuilderAPI.MetricInput? = nil
        ) {
            let lines = prompt.map { [$0] + answers } ?? []
            initialState = VState(
                jobID: jobID,
                userLines: lines,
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
            case .onAppear:
                Task { @MainActor in
                    guard !isPreview else { return }
                    await GenerationJobService.shared.resume()
                    guard let current = await state() else { return }
                    guard let jobID = current.jobID,
                          let record = GenerationJobService.shared.record(jobID: jobID) else { return }
                    await updater {
                        let answers = record.job?.dialog.compactMap(\.answer) ?? []
                        let restored = [record.prompt] + answers
                        if $0.userLines.isEmpty || ($0.userLines == [record.prompt] && !answers.isEmpty) {
                            $0.userLines = restored
                        }
                    }
                }
            case .setDraft(let text):
                let epoch = draftEpoch
                Task { @MainActor in
                    guard epoch == self.draftEpoch else { return }
                    await updater {
                        guard epoch == self.draftEpoch else { return }
                        $0.draft = text
                        $0.generationError = nil
                    }
                }
            case .selectExample(let id):
                let epoch = draftEpoch
                Task { @MainActor in
                    guard epoch == self.draftEpoch else { return }
                    guard let current = await state() else { return }
                    guard let example = current.examples.first(where: { $0.id == id }) else { return }
                    AnalyticsEvents.generateExampleSelected(exampleID: id)
                    await updater {
                        guard epoch == self.draftEpoch else { return }
                        $0.draft = example.title
                    }
                }
            case .setSourceMetric(let metric):
                Task { @MainActor in
                    await updater { $0.sourceMetric = metric }
                }
            case .send(let raw):
                draftEpoch += 1
                Task { @MainActor in
                    guard let current = await state() else { return }
                    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return }
                    guard text.count <= GenerationJobService.maximumPromptLength else {
                        await updater { $0.generationError = AnyMetricsStrings.Generate.promptTooLong }
                        return
                    }
                    if let jobID = current.jobID,
                       GenerationJobService.shared.record(jobID: jobID)?.status == .needsInput {
                        let isEdit = current.sourceMetric != nil
                        AnalyticsEvents.generatePromptSubmitted(
                            isEdit: isEdit,
                            isFollowup: true,
                            promptLength: text.count
                        )
                        AnalyticsEvents.generateAnswerSent(promptLength: text.count, isEdit: isEdit)
                        await updater {
                            $0.draft = ""
                            $0.userLines.append(text)
                            $0.isAnswering = true
                            $0.generationError = nil
                        }
                        self.notifications.send(.submitted(text))
                        do {
                            _ = try await GenerationJobService.shared.answer(jobID: jobID, text: text)
                            await updater { $0.isAnswering = false }
                        } catch {
                            await updater {
                                $0.isAnswering = false
                                $0.generationError = Self.message(for: error)
                                $0.draft = text
                            }
                        }
                        return
                    }
                    AnalyticsEvents.generatePromptSubmitted(
                        isEdit: current.sourceMetric != nil,
                        isFollowup: false,
                        promptLength: text.count
                    )
                    await updater {
                        $0.draft = ""
                        $0.userLines = [text]
                        $0.generationError = nil
                    }
                    self.notifications.send(.submitted(text))
                    let locale = Locale.preferredLanguages.first ?? "ru-RU"
                    #if DEBUG
                    let simulation = DevSettings.simulateGeneration
                    #else
                    let simulation = false
                    #endif
                    do {
                        let record = try await GenerationJobService.shared.start(
                            prompt: text,
                            locale: locale,
                            sourceMetric: current.sourceMetric,
                            simulation: simulation,
                            idempotencyKey: current.idempotencyKey
                        )
                        guard let jobID = record.jobId else { return }
                        await updater { $0.jobID = jobID }
                        await AuthSession.shared.refreshAccount()
                    } catch let error as BuilderAPI.ClientError where error.failure?.code == "PAYMENT_REQUIRED" {
                        AnalyticsEvents.generateBlockedNoCredits(
                            balance: error.failure?.balance,
                            required: error.failure?.required
                        )
                        await updater {
                            $0.userLines = []
                            $0.draft = text
                            $0.generationError = nil
                        }
                        self.notifications.send(.paymentRequired(text))
                        await AuthSession.shared.refreshAccount()
                    } catch {
                        let kept = GenerationJobService.shared.jobs.contains {
                            $0.idempotencyKey == current.idempotencyKey && $0.jobId == nil
                        }
                        let message = Self.message(for: error)
                        await updater {
                            $0.generationError = message
                            if !kept {
                                $0.userLines = []
                                $0.draft = text
                            }
                        }
                    }
                }
            case .cancel:
                draftEpoch += 1
                Task { @MainActor in
                    guard let current = await state() else { return }
                    if let jobID = current.jobID {
                        _ = try? await GenerationJobService.shared.cancel(jobID: jobID)
                    }
                    await updater {
                        $0.draft = ""
                        $0.jobID = nil
                        $0.userLines = []
                        $0.isAnswering = false
                        $0.generationError = nil
                        $0.sourceMetric = nil
                        $0.idempotencyKey = UUID().uuidString.lowercased()
                    }
                }
            case .reset:
                draftEpoch += 1
                Task { @MainActor in
                    guard let current = await state() else { return }
                    if let jobID = current.jobID,
                       let record = GenerationJobService.shared.record(jobID: jobID),
                       record.isOpen {
                        _ = try? await GenerationJobService.shared.cancel(jobID: jobID)
                    }
                    await updater {
                        $0.draft = ""
                        $0.jobID = nil
                        $0.userLines = []
                        $0.isAnswering = false
                        $0.generationError = nil
                        $0.sourceMetric = nil
                        $0.idempotencyKey = UUID().uuidString.lowercased()
                    }
                }
            }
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
