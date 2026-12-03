import Foundation

/// Semantic type of a metric value for analytics (independent of `TypeMetric` / `resultKind`).
public enum MetricValueKind: String, Codable, CaseIterable, Sendable {
    /// Resolve from history samples at analytics time.
    case auto
    case numeric
    case status
    case image
    case text
    case ip
}
