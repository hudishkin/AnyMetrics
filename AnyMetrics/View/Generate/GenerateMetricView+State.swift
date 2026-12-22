import Foundation
import VVSI

extension GenerateMetricView {

    struct ExamplePrompt: Hashable, Identifiable, Sendable {
        let id: String
        let emoji: String
        let title: String
    }

    struct VState: StateProtocol {
        enum Activity: Sendable { case idle, submitting, cancelling }

        var jobID: UUID?
        var userLines: [String] = []
        var activity: Activity = .idle
        var generationError: String?
        var examples: [ExamplePrompt] = []
        var sourceMetric: BuilderAPI.MetricInput?
        /// Retain the key until the server confirms the outcome of this attempt.
        var idempotencyKey: String = UUID().uuidString.lowercased()

        func lines(for record: GenerationJobRecord?) -> [String] {
            guard let record else { return userLines }
            let saved = [record.prompt] + (record.job?.dialog.compactMap(\.answer) ?? [])
            guard record.jobId == jobID, userLines.count > saved.count else { return saved }
            return saved + userLines.dropFirst(saved.count)
        }
    }

    enum VAction: ActionProtocol {
        case clearError
        case setSourceMetric(BuilderAPI.MetricInput?)
        case send(String, answering: UUID?)
        case cancel
        case reset(keepingSource: Bool)
    }

    enum VNotification: NotificationProtocol {
        case submitted
        case cancelled
        case paymentRequired(String)
    }
}

extension GenerateMetricView {
    /// Each phase owns both the message and the permitted action at the bottom of the screen.
    enum Phase: Equatable {
        case prompt
        case waiting(String)
        case question(BuilderAPI.Question)
        case edit(String)
        case retrySubmission(String)
        case reload
        case result

        var isWorking: Bool {
            if case .waiting = self { return true }
            return false
        }

        var question: BuilderAPI.Question? {
            if case .question(let value) = self { return value }
            return nil
        }
    }
}

extension GenerateMetricView.VState {
    func phase(
        for record: GenerationJobRecord?,
        hasMetric: Bool,
        loadingFailed: Bool,
        reconnecting: Bool
    ) -> GenerateMetricView.Phase {
        typealias Strings = AnyMetricsStrings.Generate
        if hasMetric { return .result }
        switch activity {
        case .submitting: return .waiting(Strings.waiting)
        case .cancelling: return .waiting(Strings.cancelling)
        case .idle: break
        }
        guard let record else {
            if jobID != nil { return loadingFailed ? .reload : .waiting(Strings.loading) }
            if !userLines.isEmpty, let generationError { return .retrySubmission(generationError) }
            return .prompt
        }
        if record.needsDetails { return loadingFailed ? .reload : .waiting(Strings.loading) }
        switch record.status {
        case .failed:
            let message = record.job?.error?.message ?? record.failure ?? ""
            return .edit(message.isEmpty ? Strings.History.Status.failed : message)
        case .cancelled:
            return .edit(Strings.cancelled)
        case .needsInput:
            guard let question = record.job?.question, !question.text.isEmpty,
                  question.allowsFreeText || question.options.contains(where: {
                      !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                  }) else { return .reload }
            return .question(question)
        case .completed:
            // A completed payload that couldn't be converted must never show an endless search.
            return .reload
        case .queued, .running, .none:
            return .waiting(reconnecting ? Strings.reconnecting : Strings.searching)
        }
    }
}
