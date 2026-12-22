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

    /// Includes the unclassified group when only part of the list could be ranked.
    public var groups: [(kind: MetricPhraseKind?, phrases: [MetricRankedPhrase])] {
        let kinds = MetricPhraseKind.allCases.map(Optional.some) + [nil]
        return kinds.compactMap { kind in
            let phrases = ranked.filter { $0.kind == kind }
            return phrases.isEmpty ? nil : (kind, phrases)
        }
    }
}

public struct MetricCategoricalDay: Equatable, Identifiable, Sendable {
    public let start: Date
    public let value: String?
    public let observed: Bool

    public var id: TimeInterval { start.timeIntervalSinceReferenceDate }
}

public struct MetricRankedAddress: Equatable, Identifiable, Sendable {
    public let address: String
    public let count: Int
    public let lastSeen: Date

    public var id: String { address }
}

public struct MetricIPReport: Equatable, Sendable {
    public let current: String
    public let distinctCount: Int
    public let changes: Int
    public let days: [MetricCategoricalDay]
    public let ranked: [MetricRankedAddress]
}

public enum MetricAnalyticsContent: Equatable, Sendable {
    case empty
    case numeric(MetricNumericReport)
    case status(MetricStatusReport)
    case text(MetricTextReport)
    case image(MetricImageReport)
    case ip(MetricIPReport)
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
    /// A single dot is decimal. A comma followed by three digits groups thousands (`1,234` → 1234),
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
        valueKind: MetricValueKind = .auto,
        classify: @escaping @Sendable (String) -> MetricPhraseClass? = { MetricTextRanker.classify($0) }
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
        let inPeriod = sorted.filter {
            let sampleDay = MetricAnalyticsSupport.day($0.at, calendar: calendar)
            return sampleDay >= start && sampleDay <= today
        }
        let before = sorted.filter {
            MetricAnalyticsSupport.day($0.at, calendar: calendar) < start
        }
        let kindSource = inPeriod.isEmpty ? before : inPeriod
        let registry = MetricAnalyticsStrategyRegistry.make(classify: classify)
        guard let strategy = registry.resolve(samples: kindSource, valueKind: valueKind) else {
            return MetricAnalyticsSupport.empty(period: period, start: start, end: today)
        }

        // Image analytics needs in-period samples (same as before the strategy refactor).
        if strategy.kind == .image, inPeriod.isEmpty {
            return MetricAnalyticsSupport.empty(period: period, start: start, end: today)
        }
        // Text with nothing in the window stays empty even if older content exists.
        if strategy.kind == .text, inPeriod.isEmpty {
            return MetricAnalyticsSupport.empty(period: period, start: start, end: today)
        }

        return strategy.build(
            inPeriod: inPeriod,
            before: before,
            period: period,
            start: start,
            today: today,
            calendar: calendar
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

    /// A single dot is the JSON decimal separator, even with three fractional digits.
    private static func collapsing(_ body: String, separator: Character) -> String? {
        let parts = body.split(separator: separator, omittingEmptySubsequences: false).map(String.init)
        guard parts.count > 1, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        if parts.count == 2 {
            if separator == ",", parts[1].count == 3, parts[0] != "0" {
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
