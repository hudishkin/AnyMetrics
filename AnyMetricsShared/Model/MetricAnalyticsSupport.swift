import Foundation

/// Shared helpers for analytics strategies.
enum MetricAnalyticsSupport {
    static func day(_ date: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: date)
    }

    static func dates(from start: Date, through end: Date, calendar: Calendar) -> [Date] {
        var result: [Date] = []
        var cursor = start
        while cursor <= end {
            result.append(cursor)
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        return result
    }

    static func grouped(
        _ samples: [MetricHistorySample],
        calendar: Calendar
    ) -> [Date: [MetricHistorySample]] {
        var buckets: [Date: [MetricHistorySample]] = [:]
        for sample in samples {
            buckets[day(sample.at, calendar: calendar), default: []].append(sample)
        }
        return buckets.mapValues { $0.sorted { $0.at < $1.at } }
    }

    static func empty(
        period: MetricAnalyticsPeriod,
        start: Date,
        end: Date
    ) -> MetricAnalyticsSnapshot {
        MetricAnalyticsSnapshot(
            period: period,
            domainStart: start,
            domainEnd: end,
            recordedDays: 0,
            content: .empty
        )
    }

    static func dominantHistoryKind(_ samples: [MetricHistorySample]) -> MetricHistorySample.Kind? {
        guard let last = samples.max(by: { $0.at < $1.at }) else { return nil }
        var counts: [MetricHistorySample.Kind: Int] = [:]
        for sample in samples {
            counts[sample.kind, default: 0] += 1
        }
        let maxCount = counts.values.max() ?? 0
        let leaders = counts.filter { $0.value == maxCount }.map(\.key)
        if leaders.count == 1, let only = leaders.first {
            return only
        }
        return last.kind
    }

    static func contentValues(_ samples: [MetricHistorySample]) -> [String] {
        samples.filter { $0.kind == .content }.map(\.value)
    }

    static func majority<Value>(_ values: [Value], passes: (Value) -> Bool) -> Bool {
        guard !values.isEmpty else { return false }
        let matched = values.reduce(0) { $0 + (passes($1) ? 1 : 0) }
        return matched * 2 >= values.count
    }

    static func number(in sample: MetricHistorySample) -> Double? {
        guard sample.kind == .content else { return nil }
        return sample.numericValue ?? MetricAnalytics.parseNumber(sample.value)
    }

    static func status(in sample: MetricHistorySample) -> MetricDayState? {
        guard sample.kind == .status else { return nil }
        switch sample.value {
        case MetricHistorySample.statusGood:
            return .good
        case MetricHistorySample.statusBad:
            return .bad
        default:
            return nil
        }
    }

    static func lastNumber(on date: Date, in buckets: [Date: [MetricHistorySample]]) -> Double? {
        buckets[date]?.reversed().lazy.compactMap { number(in: $0) }.first
    }

    static func lastStatus(on date: Date, in buckets: [Date: [MetricHistorySample]]) -> MetricDayState? {
        buckets[date]?.reversed().lazy.compactMap { status(in: $0) }.first
    }

    static func ipAddress(in sample: MetricHistorySample) -> String? {
        guard sample.kind == .content else { return nil }
        return IPAddressParser.normalize(sample.value)
    }

    static func lastIP(on date: Date, in buckets: [Date: [MetricHistorySample]]) -> String? {
        buckets[date]?.reversed().lazy.compactMap { ipAddress(in: $0) }.first
    }
}
