import Foundation

/// Substitutes typed date placeholders into metric request URLs on every refresh.
/// Supported tokens (case-sensitive):
/// - `{today}` → `yyyy-MM-dd` in the given timezone
/// - `{yesterday}` → previous calendar day
/// - `{date:FORMAT}` → `DateFormatter` pattern, e.g. `{date:yyyyMMdd}`
public enum DynamicURL {
    public static func resolve(
        _ url: URL,
        timezone: TimeZone = .current,
        clock: Date = Date()
    ) -> URL {
        let raw = url.absoluteString
        let resolved = resolve(raw, timezone: timezone, clock: clock)
        return URL(string: resolved) ?? url
    }

    public static func resolve(
        _ raw: String,
        timezone: TimeZone = .current,
        clock: Date = Date()
    ) -> String {
        guard raw.contains("{") else { return raw }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timezone
        let today = calendar.startOfDay(for: clock)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today.addingTimeInterval(-86_400)

        var result = raw
        result = result.replacingOccurrences(of: "{today}", with: format(today, pattern: "yyyy-MM-dd", timezone: timezone))
        result = result.replacingOccurrences(of: "{yesterday}", with: format(yesterday, pattern: "yyyy-MM-dd", timezone: timezone))

        while let range = result.range(of: "{date:") {
            guard let end = result[range.upperBound...].firstIndex(of: "}") else { break }
            let patternStart = range.upperBound
            let pattern = String(result[patternStart..<end])
            let token = String(result[range.lowerBound...end])
            let replacement = format(today, pattern: pattern, timezone: timezone)
            result.replaceSubrange(range.lowerBound...end, with: replacement)
        }
        return result
    }

    public static func containsDynamicToken(_ raw: String) -> Bool {
        raw.contains("{today}") || raw.contains("{yesterday}") || raw.contains("{date:")
    }

    private static func format(_ date: Date, pattern: String, timezone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timezone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
