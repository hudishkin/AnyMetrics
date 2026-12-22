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
        guard containsDynamicToken(raw) else { return raw }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timezone
        let today = calendar.startOfDay(for: clock)
        var result = raw
        // Match only the token itself. Decoding the entire URL would turn encoded
        // delimiters in unrelated query values into actual separators.
        for match in tokens.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)).reversed() {
            guard let range = Range(match.range, in: raw),
                  let name = Range(match.range(at: 1), in: raw) else { continue }
            let token = raw[name].removingPercentEncoding ?? String(raw[name])
            let date = token == "yesterday" ? calendar.date(byAdding: .day, value: -1, to: today) ?? today : today
            let pattern = token.hasPrefix("date:") ? String(token.dropFirst(5)) : "yyyy-MM-dd"
            result.replaceSubrange(range, with: format(date, pattern: pattern, timezone: timezone))
        }
        return result
    }

    private static let tokens = try! NSRegularExpression(
        pattern: #"(?:\{|%7[Bb])(today|yesterday|date(?::|%3[Aa])(?:(?!%7[Dd])[^{}&?#])+)(?:\}|%7[Dd])"#
    )

    public static func containsDynamicToken(_ raw: String) -> Bool {
        tokens.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)) != nil
    }

    private static func format(_ date: Date, pattern: String, timezone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timezone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
