import Foundation

public enum MetricClipboardValue: Equatable {
    case text(String)
    case image(relativePath: String)
}

public enum MetricDisplayHelpers {
    private static let justNowThreshold: TimeInterval = 10

    public static func valueString(
        for metric: Metric,
        goodLabel: String,
        badLabel: String,
        emptyLabel: String = "N/A",
        errorLabel: String = "Error"
    ) -> String {
        if metric.resultKind == .image {
            if let path = metric.resultImagePath {
                if MetricResultImageStore.shared.loadImage(relativePath: path) != nil {
                    return emptyLabel
                }
                // Path recorded but file missing/corrupt.
                return errorLabel
            }
            return (metric.refreshFailed || metric.resultWithError) ? errorLabel : emptyLabel
        }
        if metric.type == .checkStatus || ((metric.rules?.type ?? .none) != .none) {
            guard metric.updated != nil else { return metric.refreshFailed ? errorLabel : emptyLabel }
            // Status Bad/Good from last successful evaluation — not from transport failures.
            return metric.resultWithError ? badLabel : goodLabel
        }
        if metric.result.isEmpty {
            return (metric.refreshFailed || metric.resultWithError) ? errorLabel : emptyLabel
        }
        return metric.result
    }

    /// Pasteboard payload for "Copy value".
    /// A loaded image is the value: `valueString` only fills the unused text slot with the empty placeholder.
    public static func clipboardValue(
        for metric: Metric,
        goodLabel: String,
        badLabel: String,
        emptyLabel: String = "N/A",
        errorLabel: String = "Error",
        imageExists: (String) -> Bool = { MetricResultImageStore.shared.loadImage(relativePath: $0) != nil }
    ) -> MetricClipboardValue {
        if metric.resultKind == .image,
           let path = metric.resultImagePath,
           imageExists(path) {
            return .image(relativePath: path)
        }
        return .text(valueString(
            for: metric,
            goodLabel: goodLabel,
            badLabel: badLabel,
            emptyLabel: emptyLabel,
            errorLabel: errorLabel
        ))
    }

    /// Refresh failed while a previous value/status/image is still shown (tint `updated` red).
    public static func showsStaleUpdate(for metric: Metric) -> Bool {
        metric.refreshFailed
    }

    /// Previous number or status is still on screen after a failed refresh.
    public static func showsStaleValue(for metric: Metric) -> Bool {
        guard metric.refreshFailed, metric.resultKind != .image else { return false }
        if metric.type == .checkStatus || ((metric.rules?.type ?? .none) != .none) {
            return metric.updated != nil
        }
        return !metric.result.isEmpty
    }

    public static func staleMark(bundle: Bundle = Bundle(for: MetricStore.self)) -> String {
        NSLocalizedString("metric.value.stale", bundle: bundle, comment: "")
    }

    /// Lock Screen text is one short line. The localized word ("outdated" / "устарело")
    /// gets clipped, so a failed refresh is a trailing asterisk: `12000*`.
    public static let lockScreenStaleMark = "*"

    public static func lockScreenValue(_ value: String, isStale: Bool) -> String {
        guard isStale else { return value }
        if value.isEmpty { return lockScreenStaleMark }
        return value + lockScreenStaleMark
    }

    public static func relativeUpdatedString(
        for date: Date?,
        bundle: Bundle = Bundle(for: MetricStore.self)
    ) -> String? {
        guard let date else { return nil }
        let now = Date()
        let age = now.timeIntervalSince(date)
        if abs(age) < justNowThreshold {
            return NSLocalizedString("metric.updated.just-now", bundle: bundle, comment: "")
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        let pastDate = min(date, now)
        return formatter.localizedString(for: pastDate, relativeTo: now)
    }
}
