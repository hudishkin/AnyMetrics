import Foundation

public protocol MetricAnalyticsStrategy: Sendable {
    var kind: MetricValueKind { get }
    func matches(_ samples: [MetricHistorySample]) -> Bool
    func build(
        inPeriod: [MetricHistorySample],
        before: [MetricHistorySample],
        period: MetricAnalyticsPeriod,
        start: Date,
        today: Date,
        calendar: Calendar
    ) -> MetricAnalyticsSnapshot
}

public struct MetricAnalyticsStrategyRegistry: Sendable {
    public let strategies: [any MetricAnalyticsStrategy]

    public init(strategies: [any MetricAnalyticsStrategy]) {
        self.strategies = strategies
    }

    /// Detection order: status → image → ip → numeric → text.
    public static func make(
        classify: @escaping @Sendable (String) -> MetricPhraseClass? = { MetricTextRanker.classify($0) }
    ) -> MetricAnalyticsStrategyRegistry {
        MetricAnalyticsStrategyRegistry(strategies: [
            StatusAnalyticsStrategy(),
            ImageAnalyticsStrategy(),
            IPAnalyticsStrategy(),
            NumericAnalyticsStrategy(),
            TextAnalyticsStrategy(classify: classify)
        ])
    }

    public func strategy(for kind: MetricValueKind) -> (any MetricAnalyticsStrategy)? {
        strategies.first { $0.kind == kind }
    }

    public func resolve(samples: [MetricHistorySample], valueKind: MetricValueKind) -> (any MetricAnalyticsStrategy)? {
        if valueKind != .auto {
            return strategy(for: valueKind)
        }
        return strategies.first { $0.matches(samples) }
    }
}

// MARK: - Status

public struct StatusAnalyticsStrategy: MetricAnalyticsStrategy {
    public let kind: MetricValueKind = .status

    public init() {}

    public func matches(_ samples: [MetricHistorySample]) -> Bool {
        MetricAnalyticsSupport.dominantHistoryKind(samples) == .status
    }

    public func build(
        inPeriod: [MetricHistorySample],
        before: [MetricHistorySample],
        period: MetricAnalyticsPeriod,
        start: Date,
        today: Date,
        calendar: Calendar
    ) -> MetricAnalyticsSnapshot {
        let byDay = MetricAnalyticsSupport.grouped(inPeriod, calendar: calendar)
        var carried = before.reversed().lazy.compactMap { MetricAnalyticsSupport.status(in: $0) }.first
        var days: [MetricStatusDay] = []
        var started = carried != nil
        for date in MetricAnalyticsSupport.dates(from: start, through: today, calendar: calendar) {
            if let state = MetricAnalyticsSupport.lastStatus(on: date, in: byDay) {
                carried = state
                started = true
                days.append(MetricStatusDay(start: date, state: state))
            } else if started, let carried {
                days.append(MetricStatusDay(start: date, state: carried))
            } else {
                days.append(MetricStatusDay(start: date, state: .unknown))
            }
        }

        var flips = 0
        var previous = before.reversed().lazy.compactMap { MetricAnalyticsSupport.status(in: $0) }.first
        for sample in inPeriod {
            guard let state = MetricAnalyticsSupport.status(in: sample) else { continue }
            if let previous, previous != state {
                flips += 1
            }
            previous = state
        }

        let goodDays = days.filter { $0.state == .good }.count
        let badDays = days.filter { $0.state == .bad }.count
        let known = goodDays + badDays
        var streak = 0
        var best = 0
        for day in days {
            if day.state == .good {
                streak += 1
                best = max(best, streak)
            } else {
                streak = 0
            }
        }
        let recorded = Set(inPeriod.compactMap { sample -> Date? in
            guard MetricAnalyticsSupport.status(in: sample) != nil else { return nil }
            return MetricAnalyticsSupport.day(sample.at, calendar: calendar)
        }).count
        return MetricAnalyticsSnapshot(
            period: period,
            domainStart: start,
            domainEnd: today,
            recordedDays: recorded,
            content: .status(
                MetricStatusReport(
                    days: days,
                    goodDays: goodDays,
                    badDays: badDays,
                    goodShare: known == 0 ? nil : Double(goodDays) / Double(known),
                    flips: flips,
                    longestGoodStreak: best
                )
            )
        )
    }
}

// MARK: - Image

public struct ImageAnalyticsStrategy: MetricAnalyticsStrategy {
    public let kind: MetricValueKind = .image

    public init() {}

    public func matches(_ samples: [MetricHistorySample]) -> Bool {
        MetricAnalyticsSupport.dominantHistoryKind(samples) == .image
    }

    public func build(
        inPeriod: [MetricHistorySample],
        before: [MetricHistorySample],
        period: MetricAnalyticsPeriod,
        start: Date,
        today: Date,
        calendar: Calendar
    ) -> MetricAnalyticsSnapshot {
        _ = before
        let images = inPeriod.filter { $0.kind == .image }
        guard !images.isEmpty else {
            return MetricAnalyticsSupport.empty(period: period, start: start, end: today)
        }
        var counts: [Date: Int] = [:]
        for sample in images {
            let date = MetricAnalyticsSupport.day(sample.at, calendar: calendar)
            counts[date, default: 0] += 1
        }
        let days = MetricAnalyticsSupport.dates(from: start, through: today, calendar: calendar).map {
            MetricCountDay(start: $0, count: counts[$0] ?? 0)
        }
        return MetricAnalyticsSnapshot(
            period: period,
            domainStart: start,
            domainEnd: today,
            recordedDays: counts.count,
            content: .image(
                MetricImageReport(
                    days: days,
                    snapshots: images.count,
                    sources: Set(images.map(\.value)).count,
                    activeDays: counts.count
                )
            )
        )
    }
}

// MARK: - IP

public struct IPAnalyticsStrategy: MetricAnalyticsStrategy {
    public let kind: MetricValueKind = .ip

    public init() {}

    public func matches(_ samples: [MetricHistorySample]) -> Bool {
        let values = MetricAnalyticsSupport.contentValues(samples)
        return MetricAnalyticsSupport.majority(values) { IPAddressParser.isIPAddress($0) }
    }

    public func build(
        inPeriod: [MetricHistorySample],
        before: [MetricHistorySample],
        period: MetricAnalyticsPeriod,
        start: Date,
        today: Date,
        calendar: Calendar
    ) -> MetricAnalyticsSnapshot {
        let byDay = MetricAnalyticsSupport.grouped(inPeriod, calendar: calendar)
        var carried = before.reversed().lazy.compactMap { MetricAnalyticsSupport.ipAddress(in: $0) }.first
        var days: [MetricCategoricalDay] = []
        var started = carried != nil
        for date in MetricAnalyticsSupport.dates(from: start, through: today, calendar: calendar) {
            if let value = MetricAnalyticsSupport.lastIP(on: date, in: byDay) {
                carried = value
                started = true
                days.append(MetricCategoricalDay(start: date, value: value, observed: true))
            } else if started, let carried {
                days.append(MetricCategoricalDay(start: date, value: carried, observed: false))
            } else {
                days.append(MetricCategoricalDay(start: date, value: nil, observed: false))
            }
        }

        let periodIPs = inPeriod.compactMap { MetricAnalyticsSupport.ipAddress(in: $0) }
        guard let current = days.last(where: { $0.value != nil })?.value
            ?? before.reversed().lazy.compactMap({ MetricAnalyticsSupport.ipAddress(in: $0) }).first
        else {
            return MetricAnalyticsSupport.empty(period: period, start: start, end: today)
        }

        var changes = 0
        var previous = before.reversed().lazy.compactMap { MetricAnalyticsSupport.ipAddress(in: $0) }.first
        for address in periodIPs {
            if let previous, previous != address {
                changes += 1
            }
            previous = address
        }

        struct Bucket {
            var address: String
            var count: Int
            var lastSeen: Date
        }
        var buckets: [String: Bucket] = [:]
        for sample in inPeriod {
            guard let address = MetricAnalyticsSupport.ipAddress(in: sample) else { continue }
            if var existing = buckets[address] {
                existing.count += 1
                if sample.at >= existing.lastSeen {
                    existing.lastSeen = sample.at
                    existing.address = address
                }
                buckets[address] = existing
            } else {
                buckets[address] = Bucket(address: address, count: 1, lastSeen: sample.at)
            }
        }
        let ranked = buckets.values
            .map { MetricRankedAddress(address: $0.address, count: $0.count, lastSeen: $0.lastSeen) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                if lhs.lastSeen != rhs.lastSeen { return lhs.lastSeen > rhs.lastSeen }
                return lhs.address < rhs.address
            }

        let recorded = Set(inPeriod.compactMap { sample -> Date? in
            guard MetricAnalyticsSupport.ipAddress(in: sample) != nil else { return nil }
            return MetricAnalyticsSupport.day(sample.at, calendar: calendar)
        }).count

        let distinct = Set(periodIPs.isEmpty ? [current] : periodIPs).count
        return MetricAnalyticsSnapshot(
            period: period,
            domainStart: start,
            domainEnd: today,
            recordedDays: recorded,
            content: .ip(
                MetricIPReport(
                    current: current,
                    distinctCount: distinct,
                    changes: changes,
                    days: days,
                    ranked: ranked
                )
            )
        )
    }
}

// MARK: - Numeric

public struct NumericAnalyticsStrategy: MetricAnalyticsStrategy {
    public let kind: MetricValueKind = .numeric

    public init() {}

    public func matches(_ samples: [MetricHistorySample]) -> Bool {
        let content = samples.filter { $0.kind == .content }
        return MetricAnalyticsSupport.majority(content) { MetricAnalyticsSupport.number(in: $0) != nil }
    }

    public func build(
        inPeriod: [MetricHistorySample],
        before: [MetricHistorySample],
        period: MetricAnalyticsPeriod,
        start: Date,
        today: Date,
        calendar: Calendar
    ) -> MetricAnalyticsSnapshot {
        let byDay = MetricAnalyticsSupport.grouped(inPeriod, calendar: calendar)
        var carried = before.reversed().lazy.compactMap { MetricAnalyticsSupport.number(in: $0) }.first
        var points: [MetricNumericPoint] = []
        var started = carried != nil
        for date in MetricAnalyticsSupport.dates(from: start, through: today, calendar: calendar) {
            if let value = MetricAnalyticsSupport.lastNumber(on: date, in: byDay) {
                carried = value
                started = true
                points.append(MetricNumericPoint(start: date, value: value, observed: true))
            } else if started, let carried {
                points.append(MetricNumericPoint(start: date, value: carried, observed: false))
            }
        }
        guard let first = points.first, let last = points.last else {
            return MetricAnalyticsSupport.empty(period: period, start: start, end: today)
        }
        let values = points.map(\.value)
        let total = values.reduce(0, +)
        let change = last.value - first.value
        let ratio = first.value == 0 ? nil : change / first.value
        let recorded = Set(inPeriod.compactMap { sample -> Date? in
            guard MetricAnalyticsSupport.number(in: sample) != nil else { return nil }
            return MetricAnalyticsSupport.day(sample.at, calendar: calendar)
        }).count
        return MetricAnalyticsSnapshot(
            period: period,
            domainStart: start,
            domainEnd: today,
            recordedDays: recorded,
            content: .numeric(
                MetricNumericReport(
                    points: points,
                    current: last.value,
                    change: change,
                    changeRatio: ratio,
                    minimum: values.min() ?? last.value,
                    maximum: values.max() ?? last.value,
                    average: total / Double(values.count)
                )
            )
        )
    }
}

// MARK: - Text

public struct TextAnalyticsStrategy: MetricAnalyticsStrategy {
    public let kind: MetricValueKind = .text
    private let classify: @Sendable (String) -> MetricPhraseClass?

    public init(classify: @escaping @Sendable (String) -> MetricPhraseClass? = { MetricTextRanker.classify($0) }) {
        self.classify = classify
    }

    public func matches(_ samples: [MetricHistorySample]) -> Bool {
        MetricAnalyticsSupport.dominantHistoryKind(samples) == .content
            || !MetricAnalyticsSupport.contentValues(samples).isEmpty
    }

    public func build(
        inPeriod: [MetricHistorySample],
        before: [MetricHistorySample],
        period: MetricAnalyticsPeriod,
        start: Date,
        today: Date,
        calendar: Calendar
    ) -> MetricAnalyticsSnapshot {
        _ = before
        struct Bucket {
            var text: String
            var count: Int
            var lastSeen: Date
            var classification: MetricPhraseClass?
        }

        var buckets: [String: Bucket] = [:]
        var recorded: Set<Date> = []
        for sample in inPeriod where sample.kind == .content {
            let display = sample.value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !display.isEmpty else { continue }
            recorded.insert(MetricAnalyticsSupport.day(sample.at, calendar: calendar))
            let key = display.localizedLowercase
            if var existing = buckets[key] {
                existing.count += 1
                if sample.at >= existing.lastSeen {
                    existing.lastSeen = sample.at
                    existing.text = display
                }
                buckets[key] = existing
            } else {
                buckets[key] = Bucket(text: display, count: 1, lastSeen: sample.at, classification: nil)
            }
        }
        guard !buckets.isEmpty else {
            return MetricAnalyticsSupport.empty(period: period, start: start, end: today)
        }

        buckets = buckets.mapValues { bucket in
            var copy = bucket
            copy.classification = classify(copy.text)
            return copy
        }
        let classified = buckets.values.contains { $0.classification != nil }
        let ranked = buckets.values
            .map { bucket in
                MetricRankedPhrase(
                    text: bucket.text,
                    count: bucket.count,
                    kind: bucket.classification?.kind,
                    distance: bucket.classification?.distance,
                    lastSeen: bucket.lastSeen
                )
            }
            .sorted { lhs, rhs in
                if classified {
                    let leftKind = kindOrder(lhs.kind)
                    let rightKind = kindOrder(rhs.kind)
                    if leftKind != rightKind { return leftKind < rightKind }
                    let leftDistance = lhs.distance ?? .greatestFiniteMagnitude
                    let rightDistance = rhs.distance ?? .greatestFiniteMagnitude
                    if leftDistance != rightDistance { return leftDistance < rightDistance }
                }
                if lhs.lastSeen != rhs.lastSeen { return lhs.lastSeen > rhs.lastSeen }
                return lhs.text < rhs.text
            }

        let limited = classified ? Array(ranked.prefix(15)) : Array(ranked.prefix(8))
        let sampleCount = buckets.values.reduce(0) { $0 + $1.count }
        return MetricAnalyticsSnapshot(
            period: period,
            domainStart: start,
            domainEnd: today,
            recordedDays: recorded.count,
            content: .text(
                MetricTextReport(
                    ranked: limited,
                    distinctCount: buckets.count,
                    sampleCount: sampleCount,
                    classified: classified
                )
            )
        )
    }

    private func kindOrder(_ kind: MetricPhraseKind?) -> Int {
        switch kind {
        case .inspiring:
            return 0
        case .negative:
            return 1
        case .fact:
            return 2
        case nil:
            return 3
        }
    }
}
