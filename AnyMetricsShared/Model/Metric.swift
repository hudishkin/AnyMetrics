import Foundation

public struct MetricStyle: Hashable, Sendable {
    public var symbol: String
    public var hexColor: String?
    public var imageURL: URL?

    public init(symbol: String, hexColor: String? = nil, imageURL: URL? = nil) {
        self.symbol = symbol
        self.hexColor = hexColor
        self.imageURL = imageURL
    }
}

public enum MetricFormatterType: String, Codable, CaseIterable, Sendable {
    case none, currency
}

public struct MetricValueFormatter: Hashable, Sendable {
    public static let `default` = MetricValueFormatter()

    public var format: MetricFormatterType = .none
    public var length: Int?
    public var fraction: Int?

    public init(format: MetricFormatterType = .none, length: Int? = nil, fraction: Int? = nil) {
        self.format = format
        self.length = length
        self.fraction = fraction
    }
}

public enum ParseResult: Sendable {
    case value(String)
    case status(Bool)
    case image(Data)
}

public enum MetricResultKind: String, Codable, CaseIterable, Sendable {
    case content, image
}

public struct ParseRules: Hashable, Sendable {
    public enum RuleType: String, Codable, CaseIterable, Sendable {
        case none, equal, contains
    }

    public enum TextPart: String, Codable, Hashable, Sendable {
        case version, leadingNumber
    }

    /// Re-evaluated at the specified array step on every refresh.
    public struct RecordMatch: Codable, Hashable, Sendable {
        public let segment: Int
        public let keys: [String]
        public let equals: String?
        public let todayIn: String?
    }

    public static let `default` = ParseRules()

    public var parseRules: String?
    public var type: RuleType = .none
    public var value: String?
    public var caseSensitive = false
    public var record: RecordMatch?
    public var textPart: TextPart?

    public init(
        parseRules: String? = nil, type: RuleType = .none, value: String? = nil, caseSensitive: Bool = false,
        record: RecordMatch? = nil, textPart: TextPart? = nil
    ) {
        self.record = record
        self.textPart = textPart
        self.parseRules = parseRules
        self.type = type
        self.value = value
        self.caseSensitive = caseSensitive
    }
}

public struct RequestData: Hashable, Sendable {
    public var headers: [String: String]
    public var method: String
    public var url: URL
    public var timeout: Double?
    public var requestBody: String?

    public init(headers: [String: String], method: String, url: URL, timeout: Double? = nil, requestBody: String? = nil) {
        self.headers = headers
        self.method = method
        self.url = url
        self.timeout = timeout
        self.requestBody = requestBody
    }
}

public enum TypeMetric: String, Codable, CaseIterable, Sendable {
    case json, checkStatus, web
    /// Tabular text; parsed to `{ "rows": [ {header: cell}, ... ] }` then parseRules/pipeline.
    case csv
    /// RSS 2.0 feed → `{ "items": [ ... ] }`.
    case rss
    /// Atom feed → `{ "items": [ ... ] }`.
    case atom
    /// Generic XML → `{ "root": ... }`. Prefer rss/atom when applicable.
    case xml
}

public struct Metric: Hashable, Identifiable, Sendable {
    public let id: UUID
    public var title: String
    public var measure: String
    public var type: TypeMetric

    /// How the HTTP response is interpreted: parsed text/status or raw image body.
    public var resultKind: MetricResultKind = .content

    /// Semantic value type for analytics. `.auto` resolves from history at report time.
    public var valueKind: MetricValueKind = .auto

    /// Store value after parse and format
    public var result: String = ""

    /// Relative path in App Group for image result (`resultKind == .image`).
    public var resultImagePath: String?

    /// For status/rules: last evaluated Bad/Good. For content without rules: legacy error flag.
    public var resultWithError: Bool = false

    /// Last refresh/transport/parse failed; previous `result` / status / image are kept.
    public var refreshFailed: Bool = false

    public var request: RequestData?
    public var formatter: MetricValueFormatter?
    public var rules: ParseRules?

    /// Recipe schema generation. Missing / 1 = legacy parseRules only.
    public var schemaVersion: Int = 1
    /// The original v2 client also used comma-only CSV with physical lines.
    public var legacyCSV: Bool = false
    /// Optional declarative pipeline (schemaVersion ≥ 2).
    public var pipeline: TransformPipeline?

    public var created: Date = Date()
    public var updated: Date?

    public var author: String?
    public var description: String?
    public var website: URL?

    /// Gallery Pro card. Not stored for dashboard metrics.
    public var pro: Bool = false

    /// Gallery card with `request` stripped until Pro is unlocked.
    public var lock: Bool = false

    /// Widget refresh interval in seconds
    public var interval: Int?

    /// Widget visual layout preset (legacy + quick pick). Prefer `widgetAppearance` when set.
    public var widgetDesign: WidgetDesign?

    /// Full serializable widget look (per-size layout, background, visibility).
    public var widgetAppearance: WidgetAppearance?

    public var hasResult: Bool {
        switch resultKind {
        case .content:
            return !result.isEmpty
        case .image:
            return resultImagePath != nil
        }
    }

    /// Resolved appearance: custom spec or compiled preset from `widgetDesign`.
    public var resolvedAppearance: WidgetAppearance {
        if let widgetAppearance {
            return widgetAppearance
        }
        return .preset(widgetDesign ?? .default)
    }

    public init(
        id: UUID,
        title: String,
        measure: String,
        type: TypeMetric,
        resultKind: MetricResultKind = .content,
        valueKind: MetricValueKind = .auto,
        result: String = "",
        resultImagePath: String? = nil,
        resultWithError: Bool = false,
        refreshFailed: Bool = false,
        request: RequestData? = nil,
        formatter: MetricValueFormatter? = nil,
        rules: ParseRules? = nil,
        schemaVersion: Int = 1,
        legacyCSV: Bool = false,
        pipeline: TransformPipeline? = nil,
        created: Date = Date(),
        updated: Date? = nil,
        author: String? = nil,
        description: String? = nil,
        website: URL? = nil,
        interval: Int? = nil,
        widgetDesign: WidgetDesign? = nil,
        widgetAppearance: WidgetAppearance? = nil
    ) {
        self.id = id
        self.title = title
        self.measure = measure
        self.type = type
        self.resultKind = resultKind
        self.valueKind = valueKind
        self.result = result
        self.resultImagePath = resultImagePath
        self.resultWithError = resultWithError
        self.refreshFailed = refreshFailed
        self.request = request
        self.formatter = formatter
        self.rules = rules
        self.schemaVersion = schemaVersion
        self.legacyCSV = legacyCSV
        self.pipeline = pipeline
        self.created = created
        self.updated = updated
        self.author = author
        self.description = description
        self.website = website
        self.interval = interval
        self.widgetDesign = widgetDesign
        self.widgetAppearance = widgetAppearance
    }

    /// Applies a fetch/parse outcome to this metric (including image file persistence).
    public mutating func apply(parseResult: ParseResult) {
        switch parseResult {
        case .value(let valueString):
            result = valueString
            resultWithError = false
            refreshFailed = false
        case .status(let success):
            result = ""
            resultWithError = !success
            refreshFailed = false
        case .image(let data):
            do {
                let path = try MetricResultImageStore.shared.save(data: data, metricId: id)
                resultImagePath = path
                result = ""
                resultWithError = false
                refreshFailed = false
            } catch {
                // Keep previous image if present; signal stale refresh.
                refreshFailed = true
                return
            }
        }
        updated = Date()
    }

    /// Marks a transport/parse failure without overwriting the last good value/status.
    public mutating func markRefreshFailed() {
        refreshFailed = true
    }

    /// Successful value the app just saved. The widget can draw it immediately:
    /// a second request would keep the previous lock-screen entry until the fetch returns.
    /// Five minutes covers a late `reloadAllTimelines()` and stays under the shortest
    /// refresh interval (15 min), so a scheduled reload still performs a request.
    public func isReadyForWidgetDisplay(at now: Date = Date()) -> Bool {
        guard !refreshFailed, let updated else { return false }
        let age = now.timeIntervalSince(updated)
        return age >= -5 && age < 300
    }

    /// Independent copy for the dashboard. Request, value, and appearance stay the same.
    /// `created` is one second newer so the copy sorts next to the original.
    public func duplicated() -> Metric {
        var copy = Metric(
            id: UUID(),
            title: title,
            measure: measure,
            type: type,
            resultKind: resultKind,
            valueKind: valueKind,
            result: result,
            resultImagePath: nil,
            resultWithError: resultWithError,
            refreshFailed: refreshFailed,
            request: request,
            formatter: formatter,
            rules: rules,
            schemaVersion: schemaVersion,
            legacyCSV: legacyCSV,
            pipeline: pipeline,
            created: created.addingTimeInterval(1),
            updated: updated,
            author: author,
            description: description,
            website: website,
            interval: interval,
            widgetDesign: widgetDesign,
            widgetAppearance: widgetAppearance
        )
        var appearance = resolvedAppearance
        if appearance.small.background.fill == .statusGradient || appearance.medium.background.fill == .statusGradient {
            appearance.automaticPaletteIndex = WidgetStatusGradients.automaticPaletteIndex(for: self)
            copy.widgetAppearance = appearance
        }
        try? copy.persistWidgetBackgroundImages()
        copy.copyOwnedFiles(sourceResultImagePath: resultImagePath)
        return copy
    }

    /// Widget look with photo backgrounds stored under `metricId`.
    public func copyingWidgetFiles(
        to metricId: UUID,
        store: WidgetBackgroundStore = .shared
    ) -> WidgetAppearance? {
        guard var appearance = widgetAppearance else { return nil }
        appearance.small.background.fill = Self.copiedBackground(
            appearance.small.background.fill,
            metricId: metricId,
            size: .small,
            store: store
        )
        appearance.medium.background.fill = Self.copiedBackground(
            appearance.medium.background.fill,
            metricId: metricId,
            size: .medium,
            store: store
        )
        return appearance
    }

    /// Gives the copy its own image files so deleting the original does not remove them.
    private mutating func copyOwnedFiles(
        sourceResultImagePath: String?,
        backgrounds: WidgetBackgroundStore = .shared,
        results: MetricResultImageStore = .shared
    ) {
        if let appearance = copyingWidgetFiles(to: id, store: backgrounds) {
            widgetAppearance = appearance
        }
        if resultKind == .image, let path = sourceResultImagePath,
           let data = results.loadData(relativePath: path) {
            resultImagePath = try? results.save(data: data, metricId: id)
        }
    }

    private static func copiedBackground(
        _ fill: WidgetBackgroundFill,
        metricId: UUID,
        size: WidgetSizeKey,
        store: WidgetBackgroundStore
    ) -> WidgetBackgroundFill {
        guard case .image(.file(let path)) = fill,
              let data = store.loadData(relativePath: path)
        else { return fill }
        let ext = (path as NSString).pathExtension
        guard let relative = try? store.saveData(
            data,
            metricId: metricId,
            size: size,
            fileExtension: ext.isEmpty ? "jpg" : ext
        ) else { return fill }
        return .image(.file(relative))
    }

    /// Returns a copy with a new ID when a metric with the same ID already exists.
    public func duplicatingIfNeeded(in existingMetrics: Metrics) -> Metric {
        guard existingMetrics[id] != nil else { return self }
        var copy = Metric(
            id: UUID(),
            title: title,
            measure: measure,
            type: type,
            resultKind: resultKind,
            valueKind: valueKind,
            result: result,
            resultImagePath: nil,
            resultWithError: resultWithError,
            refreshFailed: false,
            request: request,
            formatter: formatter,
            rules: rules,
            schemaVersion: schemaVersion,
            legacyCSV: legacyCSV,
            pipeline: pipeline,
            created: Date(),
            updated: nil,
            author: author,
            description: description,
            website: website,
            interval: interval,
            widgetDesign: widgetDesign,
            widgetAppearance: widgetAppearance
        )
        try? copy.persistWidgetBackgroundImages()
        if resultKind == .image, let path = resultImagePath,
           let data = MetricResultImageStore.shared.loadData(relativePath: path) {
            copy.resultImagePath = try? MetricResultImageStore.shared.save(data: data, metricId: copy.id)
        }
        return copy
    }

    /// Writes inlined base64 widget backgrounds into the App Group container (sync).
    /// URL backgrounds should use `materializeWidgetBackgrounds` (async) in the widget.
    public mutating func persistWidgetBackgroundImages(
        store: WidgetBackgroundStore = .shared
    ) throws {
        guard var appearance = widgetAppearance,
              appearance.containsBase64Images || appearance.containsURLImages
        else { return }
        try appearance.materializeImportedImages(metricId: id, store: store)
        widgetAppearance = appearance
    }

    /// Materializes base64 sync + URL backgrounds async (safe for WidgetKit timeline).
    public static func materializeWidgetBackgrounds(
        _ metric: Metric,
        store: WidgetBackgroundStore = .shared,
        completion: @escaping (Metric) -> Void
    ) {
        var copy = metric
        guard var appearance = copy.widgetAppearance,
              appearance.containsBase64Images || appearance.containsURLImages
        else {
            completion(copy)
            return
        }
        appearance.materializeImportedImagesAsync(metricId: copy.id, store: store) { materialized in
            copy.widgetAppearance = materialized
            completion(copy)
        }
    }
}

public enum WidgetRefreshSchedule {
    /// Used when the metric leaves refresh timing to the system (`interval == nil`),
    /// so widgets still spread across distinct phase slots instead of waking together.
    public static let defaultInterval: TimeInterval = 15 * 60

    /// Next reload aligned to a per-metric/family phase grid of step `interval`.
    /// First wake after an arbitrary time lands in `[interval / 2, 1.5 * interval]`;
    /// steady-state refreshes stay exactly `interval` apart without drifting together.
    public static func nextRefresh(
        from date: Date,
        interval: TimeInterval,
        metricId: UUID,
        family: String? = nil
    ) -> Date {
        guard interval.isFinite, interval > 0 else { return date }
        let phase = phaseOffset(metricId: metricId, interval: interval, family: family)
        let earliest = date.timeIntervalSinceReferenceDate + interval / 2
        let cycles = ceil((earliest - phase) / interval)
        return Date(timeIntervalSinceReferenceDate: cycles * interval + phase)
    }

    /// Stable phase in `[0, interval)` derived from all 16 UUID bytes and optional widget family.
    public static func phaseOffset(
        metricId: UUID,
        interval: TimeInterval,
        family: String? = nil
    ) -> TimeInterval {
        guard interval.isFinite, interval >= 1 else { return 0 }
        let span = UInt64(min(interval.rounded(.down), 86_400))
        return TimeInterval(stableHash(metricId: metricId, family: family) % span)
    }

    /// Deterministic 64-bit FNV-1a across all UUID bytes (process-independent, unlike `Hasher`).
    private static func stableHash(metricId: UUID, family: String?) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        let prime: UInt64 = 0x100000001b3
        withUnsafeBytes(of: metricId.uuid) { bytes in
            for byte in bytes {
                hash ^= UInt64(byte)
                hash &*= prime
            }
        }
        if let family, !family.isEmpty {
            hash ^= 0xff
            hash &*= prime
            for byte in family.utf8 {
                hash ^= UInt64(byte)
                hash &*= prime
            }
        }
        return hash
    }
}
