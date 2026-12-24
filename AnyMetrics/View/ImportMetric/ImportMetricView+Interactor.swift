import VVSI
import AnyMetricsShared
@preconcurrency import Combine
import Foundation

extension ImportMetricView {

    final class Interactor: ViewStateInteractorProtocol {

        typealias S = VState
        typealias A = VAction
        typealias N = VNotification

        let notifications: PassthroughSubject<N, Never> = .init()

        private let metricStore: MetricStore
        private let parser: ImportMetricParser

        init(di: DI = .shared) {
            self.metricStore = di.metricStore
            self.parser = JsonMetricParser()
        }

        @MainActor
        func execute(
            _ state: @escaping CurrentState<S>,
            _ action: A,
            _ updater: @escaping StateUpdater<S>
        ) {
            switch action {
            case .onAppear:
                break

            case .setJsonText(let text):
                Task { @MainActor in
                    await updater { $0.jsonText = text }
                    self.validate(text: text, updater: updater)
                }

            case .importMetric:
                Task { @MainActor in
                    guard let currentState = await state() else { return }
                    self.performImport(state: currentState, updater: updater)
                }

            case .loadFile(let result):
                if let text = Self.fileText(from: result) {
                    Task { @MainActor in
                        await updater { $0.jsonText = text }
                        self.validate(text: text, updater: updater)
                    }
                } else {
                    present(error: AnyMetricsStrings.Import.Error.cannotReadFile, updater: updater)
                }

            case .clearError:
                Task { @MainActor in
                    await updater { $0.errorMessage = nil }
                }
            }
        }

        // MARK: - Private

        private func validate(text: String, updater: @escaping StateUpdater<S>) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

            guard !trimmed.isEmpty else {
                Task { @MainActor in
                    await updater {
                        $0.validation = .idle
                        $0.duplicateIdFound = false
                    }
                }
                return
            }

            guard let data = trimmed.data(using: .utf8) else {
                Task { @MainActor in
                    await updater {
                        $0.validation = .invalid(AnyMetricsStrings.Import.Error.cannotRead)
                        $0.duplicateIdFound = false
                    }
                }
                return
            }

            switch parseMetric(from: data) {
            case .success(let metric):
                let isDuplicate = metricStore.metrics[metric.id] != nil
                Task { @MainActor in
                    await updater {
                        $0.validation = .valid(metric)
                        $0.duplicateIdFound = isDuplicate
                    }
                }
            case .failure(let error):
                let message = mapDecodingError(error)
                Task { @MainActor in
                    await updater {
                        $0.validation = .invalid(message)
                        $0.duplicateIdFound = false
                    }
                }
            }
        }

        /// Files with an envelope must pass its version check. Only bare metrics
        /// may use the legacy decoder.
        private func parseMetric(from data: Data) -> Result<Metric, Error> {
            do {
                if let metric = try parser.parse(data: data).payload {
                    return .success(metric)
                }
            } catch {
                if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   object["payload"] != nil {
                    return .failure(error)
                }
            }

            var lastError: Error = MetricItemImportDataError.invalidVersion
            for decoder in Self.metricDecoders {
                do {
                    return .success(try decoder.decode(Metric.self, from: data))
                } catch {
                    lastError = error
                }
            }

            return .failure(lastError)
        }

        private static var metricDecoders: [JSONDecoder] {
            let iso8601 = JSONDecoder()
            iso8601.dateDecodingStrategy = .iso8601

            let formatted = JSONDecoder()
            let dateFormatter = DateFormatter()
            dateFormatter.locale = Locale(identifier: "en_US_POSIX")
            dateFormatter.timeZone = TimeZone(secondsFromGMT: 0)
            dateFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
            formatted.dateDecodingStrategy = .formatted(dateFormatter)

            let deferred = JSONDecoder()
            deferred.dateDecodingStrategy = .deferredToDate

            return [iso8601, formatted, deferred]
        }

        private func performImport(state: VState, updater: @escaping StateUpdater<S>) {
            guard let metric = state.validation.metric else {
                present(error: AnyMetricsStrings.Import.Error.noValidMetric, updater: updater)
                return
            }

            var importedMetric = metric.duplicatingIfNeeded(in: metricStore.metrics)
            importedMetric.updated = nil
            importedMetric.result = ""
            importedMetric.resultImagePath = nil
            importedMetric.resultWithError = false
            importedMetric.refreshFailed = false
            do {
                try importedMetric.persistWidgetBackgroundImages()
            } catch {
                present(error: AnyMetricsStrings.Metric.Export.imageUnavailable, updater: updater)
                return
            }
            notifications.send(.imported(importedMetric))
        }

        private func present(error message: String, updater: @escaping StateUpdater<S>) {
            Task { @MainActor in
                await updater { $0.errorMessage = message }
            }
        }

        private static func fileText(from result: Result<[URL], Error>) -> String? {
            guard case .success(let urls) = result, let url = urls.first else { return nil }
            let accessing = url.startAccessingSecurityScopedResource()
            defer {
                if accessing {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            guard let data = try? Data(contentsOf: url) else { return nil }
            return String(data: data, encoding: .utf8)
        }

        private func mapDecodingError(_ error: Error) -> String {
            if error is MetricItemImportDataError {
                return AnyMetricsStrings.Import.Error.unsupportedFormat
            }
            if let decodingError = error as? DecodingError {
                switch decodingError {
                case .keyNotFound(let key, _):
                    return AnyMetricsStrings.Import.Error.missingField(key.stringValue)
                case .typeMismatch(_, let context):
                    return AnyMetricsStrings.Import.Error.wrongType(
                        context.codingPath.map(\.stringValue).joined(separator: ".")
                    )
                case .valueNotFound(_, let context):
                    return AnyMetricsStrings.Import.Error.emptyValue(
                        context.codingPath.map(\.stringValue).joined(separator: ".")
                    )
                case .dataCorrupted(let context):
                    return AnyMetricsStrings.Import.Error.corruptedData(context.debugDescription)
                @unknown default:
                    return AnyMetricsStrings.Import.Error.decoding(error.localizedDescription)
                }
            }
            return AnyMetricsStrings.Import.Error.invalidJson(error.localizedDescription)
        }
    }

}
