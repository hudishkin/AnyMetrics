import Foundation

/// Persists history retention: global default, optional per-metric overrides, and “apply to all”.
public final class MetricHistoryRetentionStore: @unchecked Sendable {
    public static let shared = MetricHistoryRetentionStore()

    public static let freeDays = 7
    public static let minDays = 7
    public static let maxLimitedDays = 365
    /// Slider value that means keep history without a calendar cutoff.
    public static let unlimitedSentinel = 366
    /// Day-switcher cap when retention is unlimited (samples themselves are not pruned).
    public static let unlimitedDisplayCap = 365

    private let defaults: UserDefaults
    private let applyToAllKey = "history.retention.applyToAll"
    private let globalDaysKey = "history.retention.globalDays"
    private let overridesKey = "history.retention.overrides"

    public init(defaults: UserDefaults? = UserDefaults(suiteName: AppConfig.group)) {
        self.defaults = defaults ?? .standard
    }

    public var applyToAll: Bool {
        get { defaults.bool(forKey: applyToAllKey) }
        set { defaults.set(newValue, forKey: applyToAllKey) }
    }

    public var globalDays: Int {
        get {
            let value = defaults.integer(forKey: globalDaysKey)
            return value == 0 ? Self.freeDays : Self.clamped(value)
        }
        set { defaults.set(Self.clamped(newValue), forKey: globalDaysKey) }
    }

    /// Slider / storage value for a metric (7…365, or 366 = unlimited).
    public func storedDays(for metricId: UUID) -> Int {
        if applyToAll {
            return globalDays
        }
        return overrides[metricId.uuidString] ?? Self.freeDays
    }

    /// Calendar cutoff in days, or `nil` when unlimited.
    public func limitDays(for metricId: UUID) -> Int? {
        let days = storedDays(for: metricId)
        return Self.isUnlimited(days) ? nil : max(days, 1)
    }

    public func save(days: Int, applyToAll: Bool, metricId: UUID) {
        let clamped = Self.clamped(days)
        self.applyToAll = applyToAll
        if applyToAll {
            globalDays = clamped
            overrides = [:]
        } else {
            var map = overrides
            map[metricId.uuidString] = clamped
            overrides = map
        }
    }

    public func removeOverride(for metricId: UUID) {
        var map = overrides
        map.removeValue(forKey: metricId.uuidString)
        overrides = map
    }

    public static func clamped(_ days: Int) -> Int {
        min(max(days, minDays), unlimitedSentinel)
    }

    public static func isUnlimited(_ days: Int) -> Bool {
        days >= unlimitedSentinel
    }

    public static func requiresPro(_ days: Int) -> Bool {
        clamped(days) > freeDays
    }

    private var overrides: [String: Int] {
        get { defaults.dictionary(forKey: overridesKey) as? [String: Int] ?? [:] }
        set { defaults.set(newValue, forKey: overridesKey) }
    }
}
