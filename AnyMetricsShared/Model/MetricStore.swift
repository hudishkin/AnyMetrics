import Foundation

public typealias Metrics = [UUID: Metric]

extension CodingUserInfoKey {
    static let metricLibrary = CodingUserInfoKey(rawValue: "metricLibrary")!
}

extension Metrics: RawRepresentable {
    public init?(rawValue: String) {
        guard let result = Self.decodeFromJSON(rawValue) else { return nil }
        self = result
    }

    public var rawValue: String {
        Self.encodeToJSON(self) ?? "{}"
    }

    fileprivate static func encodeToJSON(_ metrics: Metrics) -> String? {
        let encoder = JSONEncoder()
        encoder.userInfo[.metricLibrary] = true
        guard let data = try? encoder.encode(metrics),
              let result = String(data: data, encoding: .utf8)
        else {
            return nil
        }
        return result
    }

    fileprivate static func decodeFromJSON(_ json: String) -> Metrics? {
        let decoder = JSONDecoder()
        decoder.userInfo[.metricLibrary] = true
        return try? decoder.decode(Metrics.self, from: Data(json.utf8))
    }
}

open class MetricStore {
    private let defaults: UserDefaults?
    private let key: String
    public let history: MetricHistoryStore

    public init(
        defaults: UserDefaults? = UserDefaults(suiteName: AppConfig.group),
        key: String = AppConfig.metricsKey,
        history: MetricHistoryStore? = nil
    ) {
        self.defaults = defaults
        self.key = key
        self.history = history ?? MetricHistoryStore()
    }

    public var metrics: Metrics {
        get {
            guard let json = defaults?.string(forKey: key) else {
                return [:]
            }
            return Metrics.decodeFromJSON(json) ?? [:]
        }
        set {
            var normalized = newValue
            for id in normalized.keys {
                guard var metric = normalized[id] else { continue }
                try? metric.persistWidgetBackgroundImages()
                normalized[id] = metric
            }
            guard let json = Metrics.encodeToJSON(normalized) else {
                return
            }
            defaults?.set(json, forKey: key)
        }
    }

    public func addMetric(metric: Metric, recordHistory: Bool = true) {
        var localMetrics = metrics
        localMetrics[metric.id] = metric
        metrics = localMetrics
        if recordHistory { history.recordIfChanged(metrics[metric.id] ?? metric) }
    }

    /// Puts the dashboard value into history for metrics that never refreshed after history shipped.
    public func seedHistoryFromLibrary() {
        for metric in metrics.values {
            history.seedCurrentValue(metric)
        }
    }

    /// Keeps a newer successful value when a slower refresh finishes later and fails.
    /// A metric that has already left the library is not put back.
    @discardableResult
    public func saveRefresh(_ metric: Metric) -> Metric {
        guard let existing = metrics[metric.id] else { return metric }
        // A refresh begun before an edit cannot replace the saved query or design.
        guard !MetricHistoryStore.shouldReset(existing: existing, incoming: metric) else { return existing }
        guard !Self.shouldKeepStored(existing, insteadOf: metric) else { return existing }
        var refreshed = existing
        if metric.refreshFailed {
            refreshed.markRefreshFailed()
            addMetric(metric: refreshed, recordHistory: false)
            return refreshed
        }
        refreshed.result = metric.result
        refreshed.resultWithError = metric.resultWithError
        refreshed.resultImagePath = metric.resultImagePath
        refreshed.refreshFailed = metric.refreshFailed
        refreshed.updated = metric.updated
        if existing.widgetAppearance?.containsURLImages == true,
           metric.widgetAppearance?.containsURLImages == false {
            refreshed.widgetAppearance = metric.widgetAppearance
        }
        addMetric(metric: refreshed, recordHistory: refreshed.updated != existing.updated)
        return metrics[metric.id] ?? refreshed
    }

    public static func shouldKeepStored(_ stored: Metric, insteadOf incoming: Metric) -> Bool {
        guard let storedUpdated = stored.updated else { return false }
        // A failure retains the date of the last success. Only a strictly newer
        // measurement supersedes the request that just finished.
        return storedUpdated > (incoming.updated ?? .distantPast)
    }

    // WidgetKit immediately reloads after a form save. Reuse that snapshot even for
    // a theme-only edit or a failed test, without changing the last measurement date.
    public func deferWidgetFetchAfterFormSave(id: UUID, now: Date = Date()) {
        defaults?.set(now, forKey: "\(key).formSave.\(id)")
    }

    public func shouldUseFormSnapshot(id: UUID, now: Date = Date()) -> Bool {
        guard let saved = defaults?.object(forKey: "\(key).formSave.\(id)") as? Date else { return false }
        return (0..<300).contains(now.timeIntervalSince(saved))
    }

    public func removeMetric(id: UUID) {
        removeFromLibrary(id: id)
        WidgetBackgroundStore.shared.deleteAll(for: id)
        MetricResultImageStore.shared.deleteAll(for: id)
        history.remove(id: id)
    }

    /// Drops the metric from this library and leaves its widget files in place.
    public func removeFromLibrary(id: UUID) {
        var localMetrics = metrics
        guard localMetrics[id] != nil else { return }
        defaults?.removeObject(forKey: "\(key).formSave.\(id)")
        localMetrics[id] = nil
        metrics = localMetrics
    }

    @discardableResult
    public func removeAll() -> Self {
        metrics = [:]
        return self
    }
}
