import Foundation
import Combine
import UIKit
import AnyMetricsShared
import VVSI

extension RequestFormView {
    final class Interactor: ViewStateInteractorProtocol, InitialStateProtocol {
        typealias S = VState
        typealias A = VAction
        typealias N = VNotification

        let notifications: PassthroughSubject<N, Never> = .init()
        var initialState: VState
        private(set) var document: MetricResponseDocument?
        private let session: URLSession
        private var task: Task<Void, Never>?

        init(metric: Metric? = nil, session: URLSession = .shared) {
            initialState = VState(metric: metric)
            self.session = session
        }

        deinit { task?.cancel() }

        @MainActor
        func execute(
            _ state: @escaping CurrentState<S>,
            _ action: VAction,
            _ updater: @escaping StateUpdater<S>
        ) {
            switch action {
            case .makeRequest:
                guard task == nil else { return }
                document = nil
                task = Task { @MainActor [weak self, session] in
                    defer { if !Task.isCancelled { self?.task = nil } }
                    guard !Task.isCancelled, let input = await state(), input.canMakeRequest else { return }
                    await updater {
                        $0.clearResponse()
                        $0.requestStatus = .loading
                    }
                    do {
                        try Task.checkCancellation()
                        let response = try await Self.load(input, session: session)
                        try Task.checkCancellation()
                        self?.document = response.document
                        await updater {
                            guard !Task.isCancelled else { return }
                            $0.requiresExtendedCSV = response.document?.requiresExtendedCSV
                            $0.response = response.text
                            $0.isScalar = response.document?.isScalar == true
                            $0.responseImageData = response.image
                            $0.httpStatusOK = response.httpStatusOK
                            $0.completedAt = Date()
                            $0.canSetupResponse = true
                            $0.requestStatus = .success
                        }
                        guard !Task.isCancelled else { return }
                        AnalyticsEvents.metricRequestTested(success: true)
                        self?.notifications.send(.requestCompleted)
                    } catch {
                        guard !Task.isCancelled else { return }
                        let message = error is UnsupportedResponse
                            ? AnyMetricsStrings.Addmetric.Field.unsupportedResponse
                            : ErrorMessageFormatter.message(for: error)
                        await updater {
                            guard !Task.isCancelled else { return }
                            $0.clearResponse()
                            $0.requestStatus = .error
                            $0.hasRequestError = true
                            $0.errorMessage = message
                        }
                        guard !Task.isCancelled else { return }
                        AnalyticsEvents.metricRequestTested(success: false, error: error)
                        self?.notifications.send(.error(message))
                    }
                }
            case .setRefreshInterval:
                Task { @MainActor in await updater { $0.apply(action) } }
            default:
                task?.cancel()
                task = nil
                document = nil
                Task { @MainActor in await updater { $0.apply(action) } }
            }
        }

        struct Response {
            var document: MetricResponseDocument?
            var text = ""
            var image: Data?
            var httpStatusOK: Bool?
        }

        struct UnsupportedResponse: Error {}

        static func load(_ input: S, session: URLSession) async throws -> Response {
            guard let url = input.requestUrl.requestURL else { throw URLError(.badURL) }
            let resolved = DynamicURL.resolve(url)
            let request = Fetcher.makeRequest(
                for: resolved,
                method: input.httpMethodType.rawValue,
                headers: input.httpHeaders,
                timeout: input.timeout ?? DEFAULT_TIMEOUT,
                requestBody: input.httpMethodType.hasBody ? input.requestBody : nil
            )
            let (data, response) = try await session.data(for: request)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse else { throw FetcherError.invalidData }
            let success = (200..<300).contains(http.statusCode)
            if input.checksStatus { return Response(httpStatusOK: success) }
            guard success else { throw FetcherError.httpError(statusCode: http.statusCode) }
            if input.resultKind == .image {
                guard UIImage(data: data) != nil else { throw FetcherError.invalidData }
                return Response(image: data)
            }
            guard !data.isEmpty,
                  let document = try? MetricResponseDocument(
                      data: data, type: input.typeMetric, url: resolved, schemaVersion: input.schemaVersion,
                      legacyCSV: input.legacyCSV
                  ),
                  let text = document.displayText, !text.isEmpty
            else { throw UnsupportedResponse() }
            return Response(document: document, text: text)
        }
    }
}
