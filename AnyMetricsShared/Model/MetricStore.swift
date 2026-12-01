import Foundation

public typealias Metrics = [UUID: Metric]

extension Metrics: RawRepresentable {
    public init?(rawValue: String) {
        guard let data = rawValue.data(using: .utf8),
              let result = try? JSONDecoder().decode(Metrics.self, from: data)
        else {
            return nil
        }
        self = result
    }

    public var rawValue: String {
        Self.encodeToJSON(self) ?? "{}"
    }

    fileprivate static func encodeToJSON(_ metrics: Metrics) -> String? {
        guard let data = try? JSONEncoder().encode(metrics),
              let result = String(data: data, encoding: .utf8)
        else {
            return nil
        }
        return result
    }

    fileprivate static func decodeFromJSON(_ json: String) -> Metrics? {
        guard let data = json.data(using: .utf8),
              let result = try? JSONDecoder().decode(Metrics.self, from: data)
        else {
            return nil
        }
        return result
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

    public func addMetric(metric: Metric) {
        var localMetrics = metrics
        localMetrics[metric.id] = metric
        metrics = localMetrics
        // App installs, theme saves, and refreshes all go through here.
        history.recordIfChanged(metrics[metric.id] ?? metric)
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
        if Self.shouldKeepStored(existing, insteadOf: metric) {
            // Failed refresh still leaves the old value on screen — keep history in sync.
            history.seedCurrentValue(existing)
            return existing
        }
        addMetric(metric: metric)
        return metrics[metric.id] ?? metric
    }

    public static func shouldKeepStored(_ stored: Metric, insteadOf incoming: Metric) -> Bool {
        guard let storedUpdated = stored.updated else { return false }
        let incomingUpdated = incoming.updated ?? .distantPast
        if incoming.refreshFailed && !stored.refreshFailed {
            return storedUpdated >= incomingUpdated
        }
        if !stored.refreshFailed && storedUpdated > incomingUpdated {
            return true
        }
        return false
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
        localMetrics[id] = nil
        metrics = localMetrics
    }

    @discardableResult
    public func removeAll() -> Self {
        metrics = [:]
        return self
    }
}
