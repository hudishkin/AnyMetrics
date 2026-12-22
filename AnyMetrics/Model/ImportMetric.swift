import Foundation
import AnyMetricsShared

struct MetricExportOptions: Equatable, Sendable {
    var includeRequest: Bool
    var includeWidgetStyle: Bool
    /// When the request is included, HTTP headers can still be stripped.
    var includeHeaders: Bool

    static let `default` = MetricExportOptions(
        includeRequest: true,
        includeWidgetStyle: true,
        includeHeaders: true
    )

    init(includeRequest: Bool, includeWidgetStyle: Bool, includeHeaders: Bool = true) {
        self.includeRequest = includeRequest
        self.includeWidgetStyle = includeWidgetStyle
        self.includeHeaders = includeHeaders
    }

    var canExport: Bool {
        includeRequest || includeWidgetStyle
    }
}

struct MetricExportIncludes: Codable, Equatable {
    var request: Bool
    var widgetStyle: Bool
}

struct MetricItemImportData {

    static let VERSION_JSON = "0.2"
    static let supportedVersions: Set<String> = ["0.1", "0.2"]

    let version: String
    var author: String?
    var created: Date?
    var includes: MetricExportIncludes?
    var payload: Metric?

    private init() {
        self.version = Self.VERSION_JSON
    }

    private init(author: String, created: Date = Date(), payload: Metric) {
        self.version = Self.VERSION_JSON
        self.author = author
        self.created = created
        self.payload = payload
    }

    static func exportData(for metric: Metric, options: MetricExportOptions = .default) throws -> MetricItemImportData {
        let includes = MetricExportIncludes(
            request: options.includeRequest && metric.request != nil,
            widgetStyle: options.includeWidgetStyle
        )
        guard includes.request || includes.widgetStyle else { throw MetricExportWriteError.emptySelection }

        var sanitized: Metric
        if includes.request {
            sanitized = metric
            sanitized.result = ""
            sanitized.resultImagePath = nil
            sanitized.resultWithError = false
            sanitized.refreshFailed = false
            sanitized.updated = nil
            if !options.includeHeaders {
                sanitized.request?.headers = [:]
            }
        } else {
            // Keep the required fields for legacy metric importers independent of the source.
            sanitized = Metric(id: UUID(), title: "Widget", measure: "", type: .json)
        }

        if includes.widgetStyle {
            let appearance = metric.resolvedAppearance
            guard includes.request || !appearance.containsURLImages else {
                throw WidgetBackgroundStoreError.imageUnavailableForExport
            }
            sanitized.widgetDesign = metric.widgetDesign
            sanitized.widgetAppearance = try appearance.preparingForExport()
        } else {
            sanitized.widgetAppearance = nil
            sanitized.widgetDesign = nil
        }

        var data = MetricItemImportData()
        data.author = sanitized.author
        data.created = Date()
        data.includes = includes
        data.payload = sanitized
        return data
    }

    static func fileName(title: String, id: UUID) -> String {
        let sanitizedTitle = title
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "_")
            .lowercased()
        let baseName = sanitizedTitle.isEmpty ? "metric" : sanitizedTitle
        let shortId = String(id.uuidString.prefix(8)).lowercased()
        return "\(baseName)_\(shortId).json"
    }

    static func writeFile(
        for metric: Metric,
        options: MetricExportOptions = .default
    ) throws -> URL {
        let exportData = try exportData(for: metric, options: options)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        let jsonData: Data
        do {
            jsonData = try encoder.encode(exportData)
        } catch {
            throw MetricExportWriteError.encodingFailed
        }

        guard let payload = exportData.payload else { throw MetricExportWriteError.encodingFailed }
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(fileName(title: payload.title, id: payload.id))
        do {
            try jsonData.write(to: tempURL, options: .atomic)
        } catch {
            throw MetricExportWriteError.writeFailed
        }
        return tempURL
    }
}

enum MetricExportWriteError: Error {
    case emptySelection
    case encodingFailed
    case writeFailed
}
