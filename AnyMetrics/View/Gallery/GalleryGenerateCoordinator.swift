import Foundation
import Combine

/// Owns Generate job routing for the gallery screen (job id, reopen token, live sync).
@MainActor
final class GalleryGenerateCoordinator: ObservableObject {

    @Published private(set) var jobID: UUID?
    @Published private(set) var routeToken = "new"
    @Published private(set) var resultDismissed = false

    let reopen = GenerateReopen()

    private var restoreJobID: UUID?

    /// A session still in progress, or the metric waiting for Generate New.
    func adoptIfNeeded(screenOpen: Bool) {
        guard !screenOpen else { return }
        if let liveID = GenerationJobService.shared.live?.jobId {
            restoreJobID = liveID
            if jobID == nil {
                jobID = liveID
                publishRoute()
            }
            return
        }
        guard !resultDismissed else { return }
        if let current = restoreJobID ?? jobID, shouldKeep(current) {
            adopt(current)
        }
    }

    func sync(liveJobID: UUID?) {
        if let liveJobID {
            resultDismissed = false
            restoreJobID = liveJobID
            if jobID == nil {
                jobID = liveJobID
                publishRoute()
            } else if jobID != liveJobID {
                adopt(liveJobID)
            }
            return
        }
        if resultDismissed {
            resultDismissed = false
            restoreJobID = nil
            dropRoute()
            return
        }
        if let candidate = restoreJobID ?? jobID, shouldKeep(candidate) {
            adopt(candidate)
            return
        }
        dropRoute()
    }

    func rememberJob(_ jobID: UUID) {
        resultDismissed = false
        restoreJobID = jobID
    }

    /// Opens Generate on a specific job (for example after a push tap).
    func open(jobID: UUID) {
        resultDismissed = false
        restoreJobID = jobID
        adopt(jobID)
    }

    func dismissResult() {
        resultDismissed = true
    }

    /// Tells the open screen which job to show after a pop. The link keeps the old conversation until this updates.
    func publishClosedJob() {
        var next = reopen.state
        if resultDismissed {
            next.jobID = nil
        } else if let liveID = GenerationJobService.shared.live?.jobId {
            next.jobID = liveID
        } else if let candidate = restoreJobID ?? jobID, shouldKeep(candidate) {
            next.jobID = candidate
        } else {
            next.jobID = nil
        }
        reopen.state = next
    }

    private func adopt(_ jobID: UUID) {
        self.jobID = jobID
        routeToken = jobID.uuidString
        publishRoute()
    }

    private func dropRoute() {
        jobID = nil
        routeToken = UUID().uuidString
        publishRoute()
    }

    private func publishRoute() {
        reopen.state = GenerateReopenState(jobID: jobID, token: routeToken)
    }

    private func shouldKeep(_ jobID: UUID) -> Bool {
        guard let record = GenerationJobService.shared.record(jobID: jobID) else { return false }
        if record.isOpen { return true }
        guard let job = record.job else { return false }
        return GeneratedMetricAdapter.metric(from: job) != nil
    }
}
