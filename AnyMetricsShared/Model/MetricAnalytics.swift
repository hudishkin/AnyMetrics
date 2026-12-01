import Foundation
import NaturalLanguage

public enum MetricAnalyticsPeriod: Int, CaseIterable, Identifiable, Sendable {
    case week = 7
    case month = 30
    case quarter = 90
    case year = 365

    public var id: Int { rawValue }
    public var days: Int { rawValue }
}

public enum MetricDayState: Equatable, Sendable {
    case good
    case bad
    case unknown
}

public struct MetricNumericPoint: Equatable, Identifiable, Sendable {
    public let start: Date
    public let value: Double
    public let observed: Bool

    public var id: TimeInterval { start.timeIntervalSinceReferenceDate }
}

public struct MetricNumericReport: Equatable, Sendable {
    public let points: [MetricNumericPoint]
    public let current: Double
    public let change: Double
    /// Change divided by the first point. Nil when the baseline is zero.
    public let changeRatio: Double?
    public let minimum: Double
    public let maximum: Double
    public let average: Double
}

public struct MetricStatusDay: Equatable, Identifiable, Sendable {
    public let start: Date
    public let state: MetricDayState

    public var id: TimeInterval { start.timeIntervalSinceReferenceDate }
}

public struct MetricStatusReport: Equatable, Sendable {
    public let days: [MetricStatusDay]
    public let goodDays: Int
    public let badDays: Int
    /// Share of known days that are good. Nil when every day is unknown.
    public let goodShare: Double?
    public let flips: Int
    public let longestGoodStreak: Int
}

public struct MetricCountDay: Equatable, Identifiable, Sendable {
    public let start: Date
    public let count: Int

    public var id: TimeInterval { start.timeIntervalSinceReferenceDate }
}

public struct MetricImageReport: Equatable, Sendable {
    public let days: [MetricCountDay]
    public let snapshots: Int
    public let sources: Int
    public let activeDays: Int
}

public enum MetricPhraseKind: String, CaseIterable, Equatable, Sendable {
    case inspiring
    case negative
    case fact
}

public struct MetricPhraseClass: Equatable, Sendable {
    public let kind: MetricPhraseKind
    /// Cosine distance to the nearest sample of `kind`. Smaller is a closer match.
    public let distance: Double

    public init(kind: MetricPhraseKind, distance: Double) {
        self.kind = kind
        self.distance = distance
    }
}

public struct MetricRankedPhrase: Equatable, Identifiable, Sendable {
    public let text: String
    public let count: Int
    /// Nil when this device has no embedding for the phrase language.
    public let kind: MetricPhraseKind?
    public let distance: Double?
    public let lastSeen: Date

    public var id: String { text }
}

public struct MetricTextReport: Equatable, Sendable {
    /// Inspiring, then negative, then facts. Unclassified phrases are newest first.
    public let ranked: [MetricRankedPhrase]
    public let distinctCount: Int
    public let sampleCount: Int
    public let classified: Bool
}

public enum MetricAnalyticsContent: Equatable, Sendable {
    case empty
    case numeric(MetricNumericReport)
    case status(MetricStatusReport)
    case text(MetricTextReport)
    case image(MetricImageReport)
}

public struct MetricAnalyticsSnapshot: Equatable, Sendable {
    public let period: MetricAnalyticsPeriod
    public let domainStart: Date
    public let domainEnd: Date
    /// Calendar days inside the period that contain a reading of the chosen kind.
    public let recordedDays: Int
    public let content: MetricAnalyticsContent
}

public enum MetricTextRanker {
    /// Closest on-device sample wins. A thin margin stays a fact, so trivia is not called a mood.
    public static func classify(_ text: String) -> MetricPhraseClass? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return nil }
        let language = dominantLanguage(of: trimmed)
        guard let samples = samples(for: language) else { return nil }
        if let sentence = NLEmbedding.sentenceEmbedding(for: language) {
            return decide(distances(to: samples) { sentence.distance(between: trimmed, and: $0) })
        }
        guard let words = NLEmbedding.wordEmbedding(for: language),
              let phrase = meanVector(of: trimmed, language: language, embedding: words)
        else { return nil }
        return decide(distances(from: phrase, to: samples, language: language, embedding: words))
    }

    /// How much closer the winner must be than the runner-up before it leaves the fact bucket.
    private static let minimumMargin = 0.05

    private struct Samples {
        let inspiring: [String]
        let negative: [String]
        let fact: [String]
    }

    private static func dominantLanguage(of text: String) -> NLLanguage {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        return recognizer.dominantLanguage ?? .english
    }

    private static func samples(for language: NLLanguage) -> Samples? {
        switch language {
        case .english:
            return Samples(
                inspiring: [
                    "Keep going. You are capable of wonderful things.",
                    "Hope and courage will carry you through.",
                    "A beautiful reminder that tomorrow can be better."
                ],
                negative: [
                    "I hate this awful hopeless disaster.",
                    "Everything feels terrible, sad, and frightening.",
                    "Bad news that leaves people angry and depressed."
                ],
                fact: [
                    "A neutral fact about how the world works.",
                    "An ordinary piece of trivia and information.",
                    "This states a measurable fact without emotion."
                ]
            )
        case .russian:
            return Samples(
                inspiring: [
                    "Ты справишься. Впереди хорошее и светлое.",
                    "Это вдохновляет и даёт надежду идти дальше.",
                    "Красивое напоминание, что завтра может быть лучше."
                ],
                negative: [
                    "Это ужасно, грустно и безнадёжно.",
                    "Плохие новости, от которых тяжело и страшно.",
                    "Злость, отчаяние и ничего хорошего."
                ],
                fact: [
                    "Нейтральный факт о том, как устроен мир.",
                    "Обычная справка без эмоций и оценки.",
                    "Короткое сообщение с информацией."
                ]
            )
        default:
            return nil
        }
    }

    private static func distances(
        to samples: Samples,
        measure: (String) -> Double
    ) -> [MetricPhraseKind: Double] {
        [
            .inspiring: closest(samples.inspiring, measure: measure),
            .negative: closest(samples.negative, measure: measure),
            .fact: closest(samples.fact, measure: measure)
        ]
    }

    private static func distances(
        from phrase: [Double],
        to samples: Samples,
        language: NLLanguage,
        embedding: NLEmbedding
    ) -> [MetricPhraseKind: Double] {
        func measure(_ sample: String) -> Double {
            guard let vector = meanVector(of: sample, language: language, embedding: embedding) else {
                return .greatestFiniteMagnitude
            }
            return cosineDistance(phrase, vector)
        }
        return distances(to: samples, measure: measure)
    }

    private static func closest(_ samples: [String], measure: (String) -> Double) -> Double {
        samples.map(measure).min() ?? .greatestFiniteMagnitude
    }

    private static func decide(_ distances: [MetricPhraseKind: Double]) -> MetricPhraseClass? {
        let ranked = distances.sorted { $0.value < $1.value }
        guard let best = ranked.first, let runnerUp = ranked.dropFirst().first, best.value.isFinite else { return nil }
        if best.key == .fact || runnerUp.value - best.value < minimumMargin {
            return MetricPhraseClass(kind: .fact, distance: distances[.fact] ?? best.value)
        }
        return MetricPhraseClass(kind: best.key, distance: best.value)
    }

    private static func meanVector(of text: String, language: NLLanguage, embedding: NLEmbedding) -> [Double]? {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        tokenizer.setLanguage(language)
        var sum: [Double] = []
        var count = 0
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let word = String(text[range]).lowercased()
            guard word.count >= 3, let vector = embedding.vector(for: word), !vector.isEmpty else { return true }
            if sum.isEmpty {
                sum = Array(repeating: 0, count: vector.count)
            }
            guard sum.count == vector.count else { return true }
            for index in vector.indices {
                sum[index] += vector[index]
            }
            count += 1
            return true
        }
        guard count > 0 else { return nil }
        return sum.map { $0 / Double(count) }
    }

    private static func cosineDistance(_ lhs: [Double], _ rhs: [Double]) -> Double {
        guard lhs.count == rhs.count, !lhs.isEmpty else { return .greatestFiniteMagnitude }
        var dot = 0.0
        var leftNorm = 0.0
        var rightNorm = 0.0
        for index in lhs.indices {
            dot += lhs[index] * rhs[index]
            leftNorm += lhs[index] * lhs[index]
            rightNorm += rhs[index] * rhs[index]
        }
        let denominator = (leftNorm * rightNorm).squareRoot()
        guard denominator > 0 else { return .greatestFiniteMagnitude }
        return 1 - (dot / denominator)
    }
}

public enum MetricAnalytics {
    /// Parses a stored metric value. Grouping spaces and currency marks are ignored.
    /// A single group of exactly three digits is a thousands separator (`1,234` → 1234),
    /// except after a leading zero (`0,999` → 0.999). Other single separators are decimal marks.
    public static func parseNumber(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard !trimmed.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) }) else { return nil }

        var cleaned = ""
        for scalar in trimmed.unicodeScalars {
            switch scalar {
            case " ", "\u{00A0}", "\u{202F}", "'", "’", "ʼ",
                 "$", "€", "£", "¥", "₽", "₩", "₹", "%", "‰":
                continue
            case "−", "–":
                cleaned.append("-")
            default:
                cleaned.unicodeScalars.append(scalar)
            }
        }
        guard let normalized = normalizeNumeric(cleaned), let value = Double(normalized), value.isFinite else {
            return nil
        }
        return value
    }

    /// Builds a report for `period` ending on `now`.
    ///
    /// History keeps a point when the value changes, or when the same value shows up on a new day.
    /// The daily number is the last reading that day. A day with no reading keeps the previous
    /// value, including a reading from before the period.
    public static func build(
        samples: [MetricHistorySample],
        period: MetricAnalyticsPeriod,
        now: Date = Date(),
        calendar: Calendar = .current,
        classify: @escaping (String) -> MetricPhraseClass? = MetricTextRanker.classify
    ) -> MetricAnalyticsSnapshot {
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -(period.days - 1), to: today) else {
            return MetricAnalyticsSnapshot(
                period: period,
                domainStart: today,
                domainEnd: today,
                recordedDays: 0,
                content: .empty
            )
        }

        let sorted = samples.sorted { $0.at < $1.at }
        let inPeriod = sorted.filter { day($0.at, calendar: calendar) >= start && day($0.at, calendar: calendar) <= today }
        let before = sorted.filter { day($0.at, calendar: calendar) < start }
        let kindSource = inPeriod.isEmpty ? before : inPeriod
        guard let kind = dominantKind(kindSource) else {
            return empty(period: period, start: start, end: today)
        }

        switch kind {
        case .status:
            return statusSnapshot(
                inPeriod: inPeriod,
                before: before,
                period: period,
                start: start,
                today: today,
                calendar: calendar
            )
        case .image:
            guard !inPeriod.isEmpty else { return empty(period: period, start: start, end: today) }
            return imageSnapshot(
                inPeriod: inPeriod,
                period: period,
                start: start,
                today: today,
                calendar: calendar
            )
        case .content:
            let basis = inPeriod.isEmpty ? before : inPeriod
            if isNumeric(basis) {
                return numericSnapshot(
                    inPeriod: inPeriod,
                    before: before,
                    period: period,
                    start: start,
                    today: today,
                    calendar: calendar
                )
            }
            guard !inPeriod.isEmpty else { return empty(period: period, start: start, end: today) }
            return textSnapshot(
                inPeriod: inPeriod,
                period: period,
                start: start,
                today: today,
                calendar: calendar,
                classify: classify
            )
        }
    }

    private static func numericSnapshot(
        inPeriod: [MetricHistorySample],
        before: [MetricHistorySample],
        period: MetricAnalyticsPeriod,
        start: Date,
        today: Date,
        calendar: Calendar
    ) -> MetricAnalyticsSnapshot {
        let byDay = grouped(inPeriod, calendar: calendar)
        var carried = before.reversed().lazy.compactMap { number(in: $0) }.first
        var points: [MetricNumericPoint] = []
        var started = carried != nil
        for date in dates(from: start, through: today, calendar: calendar) {
            if let value = lastNumber(on: date, in: byDay) {
                carried = value
                started = true
                points.append(MetricNumericPoint(start: date, value: value, observed: true))
            } else if started, let carried {
                points.append(MetricNumericPoint(start: date, value: carried, observed: false))
            }
        }
        guard let first = points.first, let last = points.last else {
            return empty(period: period, start: start, end: today)
        }
        let values = points.map(\.value)
        let total = values.reduce(0, +)
        let change = last.value - first.value
        let ratio = first.value == 0 ? nil : change / first.value
        let recorded = Set(inPeriod.compactMap { sample -> Date? in
            guard number(in: sample) != nil else { return nil }
            return day(sample.at, calendar: calendar)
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

    private static func statusSnapshot(
        inPeriod: [MetricHistorySample],
        before: [MetricHistorySample],
        period: MetricAnalyticsPeriod,
        start: Date,
        today: Date,
        calendar: Calendar
    ) -> MetricAnalyticsSnapshot {
        let byDay = grouped(inPeriod, calendar: calendar)
        var carried = before.reversed().lazy.compactMap { status(in: $0) }.first
        var days: [MetricStatusDay] = []
        var started = carried != nil
        for date in dates(from: start, through: today, calendar: calendar) {
            if let state = lastStatus(on: date, in: byDay) {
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
        var previous = before.reversed().lazy.compactMap { status(in: $0) }.first
        for sample in inPeriod {
            guard let state = status(in: sample) else { continue }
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
            guard status(in: sample) != nil else { return nil }
            return day(sample.at, calendar: calendar)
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

    private static func imageSnapshot(
        inPeriod: [MetricHistorySample],
        period: MetricAnalyticsPeriod,
        start: Date,
        today: Date,
        calendar: Calendar
    ) -> MetricAnalyticsSnapshot {
        let images = inPeriod.filter { $0.kind == .image }
        guard !images.isEmpty else { return empty(period: period, start: start, end: today) }
        var counts: [Date: Int] = [:]
        for sample in images {
            let date = day(sample.at, calendar: calendar)
            counts[date, default: 0] += 1
        }
        let days = dates(from: start, through: today, calendar: calendar).map {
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

    private static func textSnapshot(
        inPeriod: [MetricHistorySample],
        period: MetricAnalyticsPeriod,
        start: Date,
        today: Date,
        calendar: Calendar,
        classify: (String) -> MetricPhraseClass?
    ) -> MetricAnalyticsSnapshot {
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
            recorded.insert(day(sample.at, calendar: calendar))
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
        guard !buckets.isEmpty else { return empty(period: period, start: start, end: today) }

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

    private static func kindOrder(_ kind: MetricPhraseKind?) -> Int {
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

    private static func isNumeric(_ samples: [MetricHistorySample]) -> Bool {
        let values = samples.filter { $0.kind == .content }.map(\.value)
        guard !values.isEmpty else { return false }
        let parsed = values.reduce(0) { $0 + (parseNumber($1) == nil ? 0 : 1) }
        return parsed * 2 >= values.count
    }

    private static func dominantKind(_ samples: [MetricHistorySample]) -> MetricHistorySample.Kind? {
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

    private static func number(in sample: MetricHistorySample) -> Double? {
        guard sample.kind == .content else { return nil }
        return parseNumber(sample.value)
    }

    private static func status(in sample: MetricHistorySample) -> MetricDayState? {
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

    private static func lastNumber(on date: Date, in buckets: [Date: [MetricHistorySample]]) -> Double? {
        buckets[date]?.reversed().lazy.compactMap { number(in: $0) }.first
    }

    private static func lastStatus(on date: Date, in buckets: [Date: [MetricHistorySample]]) -> MetricDayState? {
        buckets[date]?.reversed().lazy.compactMap { status(in: $0) }.first
    }

    private static func grouped(
        _ samples: [MetricHistorySample],
        calendar: Calendar
    ) -> [Date: [MetricHistorySample]] {
        var buckets: [Date: [MetricHistorySample]] = [:]
        for sample in samples {
            buckets[day(sample.at, calendar: calendar), default: []].append(sample)
        }
        return buckets.mapValues { $0.sorted { $0.at < $1.at } }
    }

    private static func dates(from start: Date, through end: Date, calendar: Calendar) -> [Date] {
        var result: [Date] = []
        var cursor = start
        while cursor <= end {
            result.append(cursor)
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        return result
    }

    private static func day(_ date: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: date)
    }

    private static func empty(period: MetricAnalyticsPeriod, start: Date, end: Date) -> MetricAnalyticsSnapshot {
        MetricAnalyticsSnapshot(
            period: period,
            domainStart: start,
            domainEnd: end,
            recordedDays: 0,
            content: .empty
        )
    }

    private static func normalizeNumeric(_ raw: String) -> String? {
        guard !raw.isEmpty else { return nil }
        var body = raw
        var sign = ""
        if body.hasPrefix("-") || body.hasPrefix("+") {
            sign = String(body.prefix(1))
            body.removeFirst()
        }
        guard !body.isEmpty, !body.contains("-"), !body.contains("+") else { return nil }

        let hasComma = body.contains(",")
        let hasDot = body.contains(".")
        let normalized: String
        if hasComma && hasDot {
            guard let value = normalizingBothSeparators(body) else { return nil }
            normalized = value
        } else if hasComma {
            guard let value = collapsing(body, separator: ",") else { return nil }
            normalized = value
        } else if hasDot {
            guard let value = collapsing(body, separator: ".") else { return nil }
            normalized = value
        } else {
            guard body.allSatisfy(\.isNumber) else { return nil }
            normalized = body
        }
        return sign + normalized
    }

    private static func normalizingBothSeparators(_ body: String) -> String? {
        guard let comma = body.lastIndex(of: ","), let dot = body.lastIndex(of: ".") else { return nil }
        let grouping: Character = comma > dot ? "." : ","
        let decimal: Character = comma > dot ? "," : "."
        var integer = ""
        var fraction = ""
        var seenDecimal = false
        for character in body {
            if character == grouping { continue }
            if character == decimal {
                guard !seenDecimal else { return nil }
                seenDecimal = true
                continue
            }
            guard character.isNumber else { return nil }
            if seenDecimal {
                fraction.append(character)
            } else {
                integer.append(character)
            }
        }
        guard !integer.isEmpty else { return nil }
        return fraction.isEmpty ? integer : integer + "." + fraction
    }

    /// One separator character. Three-digit groups are thousands; anything else is a decimal mark.
    private static func collapsing(_ body: String, separator: Character) -> String? {
        let parts = body.split(separator: separator, omittingEmptySubsequences: false).map(String.init)
        guard parts.count > 1, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        if parts.count == 2 {
            if parts[1].count == 3, parts[0] != "0" {
                return parts.joined()
            }
            return parts[0] + "." + parts[1]
        }
        let middle = parts.dropFirst().dropLast()
        let last = parts[parts.count - 1]
        guard (1...3).contains(parts[0].count), middle.allSatisfy({ $0.count == 3 }) else { return nil }
        if last.count == 3 {
            return parts.joined()
        }
        return parts.dropLast().joined() + "." + last
    }
}
