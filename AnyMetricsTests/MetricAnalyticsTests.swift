import XCTest
import AnyMetricsShared

final class MetricAnalyticsTests: XCTestCase {

    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    }

    func testParseNumberReadsGroupedAndDecimalForms() {
        assertNumber("1 234,50", 1234.5)
        assertNumber("1\u{00A0}234,5", 1234.5)
        assertNumber("1,234.50", 1234.5)
        assertNumber("1.234,56", 1234.56)
        assertNumber("1,234", 1234)
        assertNumber("1.234", 1.234)
        assertNumber("-1.234", -1.234)
        assertNumber("1.234.567", 1234567)
        assertNumber("12,5", 12.5)
        assertNumber("0,999", 0.999)
        assertNumber("$12", 12)
        assertNumber("42%", 42)
        assertNumber("−3", -3)
        XCTAssertNil(MetricAnalytics.parseNumber("hello"))
        XCTAssertNil(MetricAnalytics.parseNumber("12 items"))
        XCTAssertNil(MetricAnalytics.parseNumber(""))
        XCTAssertNil(MetricAnalytics.parseNumber("1,23,456"))
    }

    func testCapturedNumberTakesPrecedenceOverAmbiguousFormattedText() throws {
        let reading = MetricHistorySample(at: sample("1", day: 25).at, kind: .content, value: "1,234", numericValue: 1.234)
        let saved = try JSONEncoder().encode(reading)
        let restored = try JSONDecoder().decode(MetricHistorySample.self, from: saved)
        let report = try numeric([restored])
        XCTAssertEqual(report.current, 1.234, accuracy: 0.000001)
    }

    func testThreeFractionalDigitsStayDecimalInEveryStatistic() throws {
        let report = try numeric([sample("1.234", day: 25)])
        for value in [report.current, report.minimum, report.maximum, report.average] {
            XCTAssertEqual(value, 1.234, accuracy: 0.000001)
        }
    }

    func testNumericChartUsesLastValueOfTheDayAndCarriesGaps() throws {
        let report = try numeric([
            sample("10", day: 19),
            sample("12", day: 21, hour: 9),
            sample("15", day: 21, hour: 18)
        ])

        XCTAssertEqual(report.points.map(\.value), [10, 10, 15, 15, 15, 15, 15])
        XCTAssertEqual(
            report.points.map(\.observed),
            [true, false, true, false, false, false, false]
        )
        XCTAssertEqual(report.current, 15, accuracy: 0.001)
        XCTAssertEqual(report.change, 5, accuracy: 0.001)
        XCTAssertEqual(report.changeRatio ?? 0, 0.5, accuracy: 0.001)
        XCTAssertEqual(report.minimum, 10, accuracy: 0.001)
        XCTAssertEqual(report.maximum, 15, accuracy: 0.001)
        XCTAssertEqual(report.average, 95.0 / 7.0, accuracy: 0.001)
    }

    func testValueFromBeforeThePeriodFillsTheWindow() throws {
        let snapshot = build([sample("4", day: 1)])
        guard case .numeric(let report) = snapshot.content else {
            return XCTFail("Expected a carried numeric series")
        }
        XCTAssertEqual(snapshot.recordedDays, 0)
        XCTAssertEqual(report.points.count, 7)
        XCTAssertTrue(report.points.allSatisfy { $0.value == 4 && !$0.observed })
    }

    func testChangeRatioIsNilWhenTheBaselineIsZero() throws {
        let report = try numeric([
            sample("0", day: 19),
            sample("5", day: 25)
        ])
        XCTAssertEqual(report.change, 5, accuracy: 0.001)
        XCTAssertNil(report.changeRatio)
    }

    func testOccasionalTextDoesNotHideANumericSeries() throws {
        let report = try numeric([
            sample("8", day: 23),
            sample("n/a", day: 24),
            sample("10", day: 25)
        ])
        XCTAssertEqual(report.points.map(\.value), [8, 8, 10])
        XCTAssertEqual(report.current, 10, accuracy: 0.001)
    }

    func testStatusShareStreakAndFlips() throws {
        let snapshot = build([
            sample(MetricHistorySample.statusBad, kind: .status, day: 18),
            sample(MetricHistorySample.statusGood, kind: .status, day: 20),
            sample(MetricHistorySample.statusBad, kind: .status, day: 23)
        ])
        guard case .status(let report) = snapshot.content else {
            return XCTFail("Expected a status report")
        }
        XCTAssertEqual(report.goodDays, 3)
        XCTAssertEqual(report.badDays, 4)
        XCTAssertEqual(report.goodShare ?? 0, 3.0 / 7.0, accuracy: 0.001)
        XCTAssertEqual(report.flips, 2)
        XCTAssertEqual(report.longestGoodStreak, 3)
        XCTAssertEqual(snapshot.recordedDays, 2)
    }

    func testImageCountsSnapshotsAndDistinctSources() throws {
        let snapshot = build([
            sample("https://cdn.example/a", kind: .image, day: 24),
            sample("https://cdn.example/a", kind: .image, day: 25, hour: 9),
            sample("https://cdn.example/b", kind: .image, day: 25, hour: 12)
        ])
        guard case .image(let report) = snapshot.content else {
            return XCTFail("Expected an image report")
        }
        XCTAssertEqual(report.snapshots, 3)
        XCTAssertEqual(report.sources, 2)
        XCTAssertEqual(report.activeDays, 2)
        XCTAssertEqual(snapshot.recordedDays, 2)
    }

    func testGroupsInjectedKinds() throws {
        let report = try text([
            sample("rain", day: 21),
            sample("rain", day: 22),
            sample("sunshine", day: 25)
        ]) { phrase in
            phrase == "sunshine"
                ? MetricPhraseClass(kind: .inspiring, distance: 0.2)
                : MetricPhraseClass(kind: .fact, distance: 0.5)
        }
        XCTAssertEqual(report.ranked.map(\.kind), [.inspiring, .fact])
        XCTAssertEqual(report.ranked.first?.text, "sunshine")
        XCTAssertTrue(report.classified)
    }

    func testPartialClassificationKeepsAllPhrases() throws {
        let report = try text([sample("rain", day: 21), sample("sunshine", day: 25)]) { phrase in
            phrase == "sunshine" ? MetricPhraseClass(kind: .inspiring, distance: 0.2) : nil
        }
        XCTAssertTrue(report.classified)
        XCTAssertEqual(report.groups.map(\.kind), [.inspiring, nil])
        XCTAssertEqual(report.groups.flatMap(\.phrases).map(\.text), ["sunshine", "rain"])
        XCTAssertEqual(report.groups.flatMap(\.phrases).count, report.distinctCount)
    }

    func testUnclassifiedPhrasesStayNewestFirst() throws {
        let report = try text([
            sample("rain", day: 19),
            sample("rain", day: 20),
            sample("Rain", day: 21),
            sample("rain", day: 22),
            sample("sunshine", day: 25)
        ]) { _ in nil }
        XCTAssertEqual(report.ranked.map(\.text), ["sunshine", "rain"])
        XCTAssertEqual(report.ranked.last?.count, 4)
        XCTAssertFalse(report.classified)
        XCTAssertEqual(report.distinctCount, 2)
    }

    func testTextOutsideThePeriodIsNotRanked() throws {
        let old = calendar.date(byAdding: .day, value: -400, to: now)!
        let report = try text([
            MetricHistorySample(at: old, kind: .content, value: "ancient"),
            sample("fresh", day: 25)
        ]) { _ in nil }
        XCTAssertEqual(report.ranked.map(\.text), ["fresh"])
    }

    func testSentencesStayText() throws {
        let snapshot = build([
            sample("Ship the widget", day: 24),
            sample("12 items", day: 25)
        ])
        guard case .text = snapshot.content else {
            return XCTFail("Expected a text report")
        }
    }

    func testIPAddressesAreNotNumeric() throws {
        let snapshot = build([
            sample("192.168.1.1", day: 23),
            sample("192.168.1.2", day: 24),
            sample("10.0.0.1", day: 25)
        ])
        guard case .ip(let report) = snapshot.content else {
            return XCTFail("Expected an IP report, got \(snapshot.content)")
        }
        XCTAssertEqual(report.current, "10.0.0.1")
        XCTAssertEqual(report.distinctCount, 3)
        XCTAssertEqual(report.changes, 2)
        // Same frequency → newest first.
        XCTAssertEqual(report.ranked.map(\.address), ["10.0.0.1", "192.168.1.2", "192.168.1.1"])
    }

    func testIPv6IsDetected() throws {
        let snapshot = build([
            sample("2001:db8::1", day: 24),
            sample("2001:db8::2", day: 25)
        ])
        guard case .ip(let report) = snapshot.content else {
            return XCTFail("Expected an IP report")
        }
        XCTAssertEqual(report.distinctCount, 2)
        XCTAssertEqual(report.changes, 1)
    }

    func testForcedValueKindOverridesDetection() throws {
        let snapshot = MetricAnalytics.build(
            samples: [sample("192.168.0.1", day: 25)],
            period: .week,
            now: now,
            calendar: calendar,
            valueKind: .text,
            classify: { _ in nil }
        )
        guard case .text(let report) = snapshot.content else {
            return XCTFail("Expected forced text report")
        }
        XCTAssertEqual(report.ranked.map(\.text), ["192.168.0.1"])
    }

    func testIPAddressParser() {
        XCTAssertTrue(IPAddressParser.isIPAddress("8.8.8.8"))
        XCTAssertTrue(IPAddressParser.isIPAddress(" 127.0.0.1 "))
        XCTAssertTrue(IPAddressParser.isIPAddress("[2001:db8::1]"))
        XCTAssertTrue(IPAddressParser.isIPAddress("2001:db8::1/64"))
        XCTAssertFalse(IPAddressParser.isIPAddress("12 items"))
        XCTAssertFalse(IPAddressParser.isIPAddress("1.2"))
        XCTAssertFalse(IPAddressParser.isIPAddress(""))
        XCTAssertEqual(IPAddressParser.normalize("192.168.0.1"), "192.168.0.1")
    }

    func testEmptyHistory() {
        let snapshot = build([])
        XCTAssertEqual(snapshot.content, .empty)
        XCTAssertEqual(snapshot.domainStart, date(day: 19, hour: 0))
        XCTAssertEqual(snapshot.domainEnd, date(day: 25, hour: 0))
    }

    func testEnglishPhrasesSeparateFactFromMood() throws {
        let fact = MetricTextRanker.classify(
            "Fish that live more than 800 meters below the ocean surface don't have eyes."
        )
        let hope = MetricTextRanker.classify(
            "Keep going. You are capable of wonderful things and tomorrow is full of hope."
        )
        let bleak = MetricTextRanker.classify(
            "I hate this awful hopeless disaster and everything feels terrible."
        )
        guard let fact, let hope, let bleak else {
            throw XCTSkip("Phrase embedding is unavailable")
        }
        XCTAssertEqual(fact.kind, .fact)
        XCTAssertEqual(hope.kind, .inspiring)
        XCTAssertEqual(bleak.kind, .negative)
    }

    private var now: Date { date(day: 25, hour: 15) }

    private func build(
        _ samples: [MetricHistorySample],
        period: MetricAnalyticsPeriod = .week,
        classify: @escaping @Sendable (String) -> MetricPhraseClass? = { _ in nil }
    ) -> MetricAnalyticsSnapshot {
        MetricAnalytics.build(
            samples: samples,
            period: period,
            now: now,
            calendar: calendar,
            classify: classify
        )
    }

    private func numeric(_ samples: [MetricHistorySample]) throws -> MetricNumericReport {
        let snapshot = build(samples)
        guard case .numeric(let report) = snapshot.content else {
            XCTFail("Expected a numeric report")
            throw Failure.unexpected
        }
        return report
    }

    private func text(
        _ samples: [MetricHistorySample],
        classify: @escaping @Sendable (String) -> MetricPhraseClass?
    ) throws -> MetricTextReport {
        let snapshot = build(samples, classify: classify)
        guard case .text(let report) = snapshot.content else {
            XCTFail("Expected a text report")
            throw Failure.unexpected
        }
        return report
    }

    private func sample(
        _ value: String,
        kind: MetricHistorySample.Kind = .content,
        day: Int,
        hour: Int = 12
    ) -> MetricHistorySample {
        MetricHistorySample(at: date(day: day, hour: hour), kind: kind, value: value)
    }

    private func assertNumber(_ raw: String, _ expected: Double, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(MetricAnalytics.parseNumber(raw) ?? .nan, expected, accuracy: 0.000_001, file: file, line: line)
    }

    private func date(day: Int, hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    private enum Failure: Error {
        case unexpected
    }
}
