import XCTest
import UIKit
import AnyMetricsShared

final class MetricHistoryTests: XCTestCase {

    private var directory: URL!
    private var resultsDirectory: URL!
    private var results: MetricResultImageStore!
    private var history: MetricHistoryStore!
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MetricHistoryTests-\(UUID().uuidString)", isDirectory: true)
        resultsDirectory = directory.appendingPathComponent("results", isDirectory: true)
        results = MetricResultImageStore(directoryURL: resultsDirectory)
        history = MetricHistoryStore(retentionDays: 7, directoryURL: directory, results: results)
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    func testNumericSnapshotKeepsMachineAndLocalizedDecimals() throws {
        var current = metric(id: UUID(), result: "1.234", at: now)
        XCTAssertEqual(MetricHistoryStore.snapshot(of: current)?.numericValue, 1.234)
        let formatter = MetricValueFormatter(format: .currency, fraction: 3)
        current.formatter = formatter
        current.result = formatter.formatValue("1.234")
        let number = try XCTUnwrap(MetricHistoryStore.snapshot(of: current)?.numericValue)
        XCTAssertEqual(number, 1.234, accuracy: 0.000001)
    }

    func testSameValueIsStoredOnce() {
        let id = UUID()
        let first = metric(id: id, result: "10", at: date(day: 25, hour: 9))
        let second = metric(id: id, result: "10", at: date(day: 25, hour: 12))

        history.recordIfChanged(first, now: now, calendar: calendar)
        history.recordIfChanged(second, now: now, calendar: calendar)

        let samples = samples(for: id)
        XCTAssertEqual(samples.count, 1)
        XCTAssertEqual(samples[0].value, "10")
        XCTAssertEqual(samples[0].at, date(day: 25, hour: 9))
    }

    func testChangedValueKeepsEachTime() {
        let id = UUID()
        history.recordIfChanged(metric(id: id, result: "10", at: date(day: 25, hour: 9)), now: now, calendar: calendar)
        history.recordIfChanged(metric(id: id, result: "12", at: date(day: 25, hour: 11)), now: now, calendar: calendar)
        history.recordIfChanged(metric(id: id, result: "10", at: date(day: 25, hour: 15)), now: now, calendar: calendar)

        let samples = samples(for: id)
        XCTAssertEqual(samples.map(\.value), ["10", "12", "10"])
        XCTAssertEqual(samples.map(\.at), [date(day: 25, hour: 9), date(day: 25, hour: 11), date(day: 25, hour: 15)])
    }

    func testStatusFlipIsAChange() {
        let id = UUID()
        history.recordIfChanged(
            metric(id: id, type: .checkStatus, resultWithError: false, at: date(day: 25, hour: 8)),
            now: now,
            calendar: calendar
        )
        history.recordIfChanged(
            metric(id: id, type: .checkStatus, resultWithError: false, at: date(day: 25, hour: 9)),
            now: now,
            calendar: calendar
        )
        history.recordIfChanged(
            metric(id: id, type: .checkStatus, resultWithError: true, at: date(day: 25, hour: 10)),
            now: now,
            calendar: calendar
        )

        XCTAssertEqual(samples(for: id).map(\.value), [MetricHistorySample.statusGood, MetricHistorySample.statusBad])
    }

    func testSameStatusOnANewDayIsRecordedSoTodayIsNotEmpty() {
        let id = UUID()
        history.recordIfChanged(
            metric(id: id, type: .checkStatus, resultWithError: false, at: date(day: 24, hour: 8)),
            now: now,
            calendar: calendar
        )
        history.recordIfChanged(
            metric(id: id, type: .checkStatus, resultWithError: false, at: date(day: 25, hour: 9)),
            now: now,
            calendar: calendar
        )

        let days = history.days(for: id, now: now, calendar: calendar)
        let yesterday = days.first { calendar.isDate($0.start, inSameDayAs: date(day: 24, hour: 0)) }
        let today = days.last
        XCTAssertEqual(yesterday?.samples.map(\.value), [MetricHistorySample.statusGood])
        XCTAssertEqual(today?.samples.map(\.value), [MetricHistorySample.statusGood])
    }

    func testSeedCurrentValuePreservesOriginalMeasurementTime() {
        let id = UUID()
        history.recordIfChanged(
            metric(id: id, type: .checkStatus, resultWithError: false, at: date(day: 20, hour: 8)),
            now: now,
            calendar: calendar
        )
        history.seedCurrentValue(
            metric(id: id, type: .checkStatus, resultWithError: false, at: date(day: 20, hour: 8)),
            now: now,
            calendar: calendar
        )

        XCTAssertEqual(samples(for: id).map(\.at), [date(day: 20, hour: 8)])
    }

    func testImageHistoryStoresTheRequestURL() throws {
        let id = UUID()
        let path = try results.save(data: solidPNG(color: .red), metricId: id)
        history.recordIfChanged(
            metric(id: id, resultKind: .image, resultImagePath: path, url: "https://example.com/a.png", at: date(day: 24, hour: 10)),
            now: now,
            calendar: calendar
        )
        history.recordIfChanged(
            metric(id: id, resultKind: .image, resultImagePath: path, url: "https://example.com/a.png", at: date(day: 25, hour: 10)),
            now: now,
            calendar: calendar
        )
        history.recordIfChanged(
            metric(id: id, resultKind: .image, resultImagePath: path, url: "https://example.com/b.png", at: date(day: 25, hour: 12)),
            now: now,
            calendar: calendar
        )

        let samples = samples(for: id)
        // Same URL on a new day is kept once per day; a different URL always adds a point.
        XCTAssertEqual(samples.map(\.kind), [.image, .image, .image])
        XCTAssertEqual(
            samples.map(\.value),
            [
                "https://example.com/a.png",
                "https://example.com/a.png",
                "https://example.com/b.png"
            ]
        )
        XCTAssertEqual(samples[2].imageURL, URL(string: "https://example.com/b.png"))
    }

    func testImageHistoryFreezesBytesPerPoint() throws {
        let id = UUID()
        let livePath = try results.save(data: solidPNG(color: .red), metricId: id)
        history.recordIfChanged(
            metric(
                id: id,
                resultKind: .image,
                resultImagePath: livePath,
                url: "https://example.com/potd",
                at: date(day: 24, hour: 10)
            ),
            now: now,
            calendar: calendar
        )

        // Live file is overwritten with a different image; history must keep yesterday's bytes.
        _ = try results.save(data: solidPNG(color: .blue), metricId: id)
        history.recordIfChanged(
            metric(
                id: id,
                resultKind: .image,
                resultImagePath: livePath,
                url: "https://example.com/potd",
                at: date(day: 25, hour: 10)
            ),
            now: now,
            calendar: calendar
        )

        let samples = samples(for: id)
        XCTAssertEqual(samples.count, 2)
        let yesterdayPath = try XCTUnwrap(samples[0].imagePath)
        let todayPath = try XCTUnwrap(samples[1].imagePath)
        XCTAssertNotEqual(yesterdayPath, todayPath)
        XCTAssertNotEqual(yesterdayPath, livePath)
        XCTAssertNotNil(results.loadData(relativePath: yesterdayPath))
        XCTAssertNotNil(results.loadData(relativePath: todayPath))

        let preview = samples[0].previewMetric(
            from: metric(id: id, resultKind: .image, resultImagePath: livePath, url: "https://example.com/potd", at: now)
        )
        XCTAssertEqual(preview.resultImagePath, yesterdayPath)
    }

    func testSameURLSameDayRefreshesFrozenImageWhenLiveBytesChange() throws {
        let id = UUID()
        let livePath = try results.save(data: solidPNG(color: .red), metricId: id)
        history.recordIfChanged(
            metric(
                id: id,
                resultKind: .image,
                resultImagePath: livePath,
                url: "https://example.com/potd",
                at: date(day: 25, hour: 9)
            ),
            now: now,
            calendar: calendar
        )
        let firstPath = try XCTUnwrap(samples(for: id).first?.imagePath)
        let firstBytes = try XCTUnwrap(results.loadData(relativePath: firstPath))

        // Dashboard refreshes the live file; URL is unchanged the same day.
        _ = try results.save(data: solidPNG(color: .blue), metricId: id)
        let liveBytes = try XCTUnwrap(results.loadData(relativePath: livePath))
        XCTAssertNotEqual(liveBytes, firstBytes)

        history.recordIfChanged(
            metric(
                id: id,
                resultKind: .image,
                resultImagePath: livePath,
                url: "https://example.com/potd",
                at: date(day: 25, hour: 9)
            ),
            now: now,
            calendar: calendar
        )

        let samples = samples(for: id)
        XCTAssertEqual(samples.count, 1)
        let todayPath = try XCTUnwrap(samples[0].imagePath)
        let todayBytes = try XCTUnwrap(results.loadData(relativePath: todayPath))
        XCTAssertNotEqual(todayPath, firstPath)
        XCTAssertNotEqual(todayBytes, firstBytes)
        XCTAssertNil(
            results.loadData(relativePath: firstPath),
            "Stale freeze for the same day must be deleted"
        )
    }

    func testImageHistoryRemoveDeletesSnapshots() throws {
        let id = UUID()
        let livePath = try results.save(data: solidPNG(color: .red), metricId: id)
        history.recordIfChanged(
            metric(
                id: id,
                resultKind: .image,
                resultImagePath: livePath,
                url: "https://example.com/a.png",
                at: date(day: 25, hour: 10)
            ),
            now: now,
            calendar: calendar
        )
        let path = try XCTUnwrap(samples(for: id).first?.imagePath)
        XCTAssertNotNil(results.loadData(relativePath: path))

        history.remove(id: id)
        XCTAssertNil(results.loadData(relativePath: path))
        XCTAssertNotNil(results.loadData(relativePath: livePath), "Live result file must stay")
    }

    func testFailedRefreshIsNotRecorded() {
        let id = UUID()
        history.recordIfChanged(metric(id: id, result: "10", at: date(day: 25, hour: 9)), now: now, calendar: calendar)
        history.recordIfChanged(
            metric(id: id, result: "99", refreshFailed: true, at: date(day: 25, hour: 10)),
            now: now,
            calendar: calendar
        )

        XCTAssertEqual(samples(for: id).map(\.value), ["10"])
    }

    func testSamplesOlderThanRetentionAreDropped() {
        let id = UUID()
        history.recordIfChanged(metric(id: id, result: "old", at: date(day: 18, hour: 12)), now: now, calendar: calendar)
        history.recordIfChanged(metric(id: id, result: "edge", at: date(day: 19, hour: 12)), now: now, calendar: calendar)
        history.recordIfChanged(metric(id: id, result: "today", at: date(day: 25, hour: 12)), now: now, calendar: calendar)

        let days = history.days(for: id, now: now, calendar: calendar)
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.first?.start, calendar.startOfDay(for: date(day: 19, hour: 0)))
        XCTAssertEqual(days.last?.start, calendar.startOfDay(for: now))
        XCTAssertEqual(days.first?.samples.map(\.value), ["edge"])
        XCTAssertEqual(days.last?.samples.map(\.value), ["today"])
        XCTAssertTrue(days.dropFirst().dropLast().allSatisfy { $0.samples.isEmpty })
    }

    func testRetentionDaysIsAParameter() {
        let short = MetricHistoryStore(retentionDays: 3, directoryURL: directory.appendingPathComponent("short", isDirectory: true))
        let id = UUID()
        short.recordIfChanged(metric(id: id, result: "gone", at: date(day: 22, hour: 12)), now: now, calendar: calendar)
        short.recordIfChanged(metric(id: id, result: "kept", at: date(day: 23, hour: 12)), now: now, calendar: calendar)

        let days = short.days(for: id, now: now, calendar: calendar)
        XCTAssertEqual(days.count, 3)
        XCTAssertEqual(days.flatMap(\.samples).map(\.value), ["kept"])
    }

    func testUnlimitedRetentionKeepsOldSamples() {
        let suiteName = "AnyMetrics.MetricHistoryTests.unlimited.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: suiteName)!
        defer { suite.removePersistentDomain(forName: suiteName) }
        let policy = MetricHistoryRetentionStore(defaults: suite)
        policy.applyToAll = true
        policy.globalDays = MetricHistoryRetentionStore.unlimitedSentinel
        let store = MetricHistoryStore(
            directoryURL: directory.appendingPathComponent("unlimited", isDirectory: true),
            results: results,
            retention: policy
        )
        let id = UUID()
        store.recordIfChanged(metric(id: id, result: "old", at: date(day: 1, hour: 12)), now: now, calendar: calendar)
        store.recordIfChanged(metric(id: id, result: "today", at: date(day: 25, hour: 12)), now: now, calendar: calendar)

        let samples = store.days(for: id, now: now, calendar: calendar).flatMap(\.samples)
        XCTAssertEqual(samples.map(\.value), ["old", "today"])
        XCTAssertNil(store.limitDays(for: id))
    }

    func testRetentionSettingsApplyToAllAndPerMetric() {
        let suiteName = "AnyMetrics.MetricHistoryTests.policy.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: suiteName)!
        defer { suite.removePersistentDomain(forName: suiteName) }
        let policy = MetricHistoryRetentionStore(defaults: suite)
        let a = UUID()
        let b = UUID()

        policy.save(days: 30, applyToAll: false, metricId: a)
        XCTAssertFalse(policy.applyToAll)
        XCTAssertEqual(policy.storedDays(for: a), 30)
        XCTAssertEqual(policy.storedDays(for: b), MetricHistoryRetentionStore.freeDays)

        policy.save(days: MetricHistoryRetentionStore.unlimitedSentinel, applyToAll: true, metricId: a)
        XCTAssertTrue(policy.applyToAll)
        XCTAssertNil(policy.limitDays(for: a))
        XCTAssertNil(policy.limitDays(for: b))
        XCTAssertEqual(policy.storedDays(for: b), MetricHistoryRetentionStore.unlimitedSentinel)
    }

    func testIndividualOverrideKeepsOtherMetricsGlobalWindowAfterReload() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let policy = MetricHistoryRetentionStore(defaults: defaults)
        let a = UUID(), b = UUID()
        policy.save(days: 60, applyToAll: true, metricId: a)
        let store = MetricHistoryStore(directoryURL: directory, retention: policy)
        let old = metric(id: b, result: "42", at: date(day: 10, hour: 9))
        store.recordIfChanged(old, now: now, calendar: calendar)
        policy.save(days: 30, applyToAll: false, metricId: a)
        let reopened = MetricHistoryStore(directoryURL: directory, retention: MetricHistoryRetentionStore(defaults: defaults))
        XCTAssertEqual(reopened.limitDays(for: a), 30)
        XCTAssertEqual(reopened.limitDays(for: b), 60)
        let days = reopened.days(for: b, now: now, calendar: calendar)
        XCTAssertEqual(days.flatMap(\.samples).map(\.value), ["42"])
    }

    func testClearingHistoryPreservesSettingsAndWaitsForANewMeasurement() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let policy = MetricHistoryRetentionStore(defaults: defaults)
        let id = UUID()
        policy.save(days: 30, applyToAll: false, metricId: id)
        let store = MetricHistoryStore(directoryURL: directory, results: results, retention: policy)
        let path = try results.save(data: solidPNG(color: .red), metricId: id)
        var current = metric(id: id, resultKind: .image, resultImagePath: path, url: "https://example.com", at: now)
        store.recordIfChanged(current, now: now, calendar: calendar)
        let frozen = try XCTUnwrap(store.days(for: id, now: now, calendar: calendar).last?.samples.first?.imagePath)
        store.clear(id: id)
        XCTAssertNil(results.loadData(relativePath: frozen))
        XCTAssertNotNil(results.loadData(relativePath: path))
        let reopened = MetricHistoryStore(directoryURL: directory, results: results, retention: policy)
        reopened.seedCurrentValue(current, now: now, calendar: calendar)
        XCTAssertEqual(reopened.limitDays(for: id), 30)
        XCTAssertTrue(reopened.days(for: id, now: now, calendar: calendar).flatMap(\.samples).isEmpty)
        current.updated = now.addingTimeInterval(1)
        reopened.recordIfChanged(current, now: now, calendar: calendar)
        XCTAssertEqual(reopened.days(for: id, now: now, calendar: calendar).last?.samples.first?.at, current.updated)
        reopened.remove(id: id)
        XCTAssertEqual(policy.storedDays(for: id), 7)
    }

    func testNoStatusOrImageBeforeFirstResponse() {
        let id = UUID()
        var status = metric(id: id, type: .checkStatus, at: now)
        status.updated = nil
        history.recordIfChanged(status, now: now, calendar: calendar)
        status.markRefreshFailed()
        history.seedCurrentValue(status, now: now, calendar: calendar)
        var image = metric(id: id, resultKind: .image, url: "https://example.com", at: now)
        history.recordIfChanged(image, now: now, calendar: calendar)
        image.resultImagePath = "missing.png"
        history.recordIfChanged(image, now: now, calendar: calendar)
        XCTAssertTrue(samples(for: id).isEmpty)
        status.apply(parseResult: .status(false))
        status.updated = now
        history.recordIfChanged(status, now: now, calendar: calendar)
        XCTAssertEqual(samples(for: id).map(\.value), [MetricHistorySample.statusBad])
    }

    func testReapplyRetentionPrunesAfterShortening() {
        let suiteName = "AnyMetrics.MetricHistoryTests.reapply.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: suiteName)!
        defer { suite.removePersistentDomain(forName: suiteName) }
        let policy = MetricHistoryRetentionStore(defaults: suite)
        policy.applyToAll = true
        policy.globalDays = MetricHistoryRetentionStore.unlimitedSentinel
        let store = MetricHistoryStore(
            directoryURL: directory.appendingPathComponent("reapply", isDirectory: true),
            results: results,
            retention: policy
        )
        let id = UUID()
        store.recordIfChanged(metric(id: id, result: "old", at: date(day: 1, hour: 12)), now: now, calendar: calendar)
        store.recordIfChanged(metric(id: id, result: "edge", at: date(day: 19, hour: 12)), now: now, calendar: calendar)
        store.recordIfChanged(metric(id: id, result: "today", at: date(day: 25, hour: 12)), now: now, calendar: calendar)

        policy.globalDays = 7
        store.reapplyRetention(for: [id], now: now, calendar: calendar)
        let samples = store.days(for: id, now: now, calendar: calendar).flatMap(\.samples)
        XCTAssertEqual(samples.map(\.value), ["edge", "today"])
    }

    func testDayListGroupsByCalendarDay() {
        let id = UUID()
        history.recordIfChanged(metric(id: id, result: "1", at: date(day: 24, hour: 8)), now: now, calendar: calendar)
        history.recordIfChanged(metric(id: id, result: "2", at: date(day: 24, hour: 18)), now: now, calendar: calendar)
        history.recordIfChanged(metric(id: id, result: "3", at: date(day: 25, hour: 9)), now: now, calendar: calendar)

        let days = history.days(for: id, now: now, calendar: calendar)
        let yesterday = days.first { calendar.isDate($0.start, inSameDayAs: date(day: 24, hour: 0)) }
        let today = days.last
        XCTAssertEqual(yesterday?.samples.map(\.value), ["1", "2"])
        XCTAssertEqual(today?.samples.map(\.value), ["3"])
    }

    func testDaySummariesAreLightweightAndSamplesLoadPerDay() {
        let id = UUID()
        history.recordIfChanged(metric(id: id, result: "1", at: date(day: 24, hour: 8)), now: now, calendar: calendar)
        history.recordIfChanged(metric(id: id, result: "2", at: date(day: 24, hour: 18)), now: now, calendar: calendar)
        history.recordIfChanged(metric(id: id, result: "3", at: date(day: 25, hour: 9)), now: now, calendar: calendar)

        let summaries = history.daySummaries(for: id, now: now, calendar: calendar)
        XCTAssertEqual(summaries.count, 7)
        let yesterday = summaries.first { calendar.isDate($0.start, inSameDayAs: date(day: 24, hour: 0)) }
        let today = summaries.last
        XCTAssertEqual(yesterday?.sampleCount, 2)
        XCTAssertEqual(today?.sampleCount, 1)
        XCTAssertEqual(summaries.filter(\.isEmpty).count, 5)

        let daySamples = history.samples(
            for: id,
            on: date(day: 24, hour: 0),
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(daySamples.map(\.value), ["1", "2"])
        XCTAssertEqual(
            history.samples(for: id, on: date(day: 20, hour: 0), now: now, calendar: calendar),
            []
        )
    }

    func testSamplesByDayIndexLoadsChunkInOnePass() {
        let id = UUID()
        history.recordIfChanged(metric(id: id, result: "1", at: date(day: 24, hour: 8)), now: now, calendar: calendar)
        history.recordIfChanged(metric(id: id, result: "2", at: date(day: 24, hour: 18)), now: now, calendar: calendar)
        history.recordIfChanged(metric(id: id, result: "3", at: date(day: 25, hour: 9)), now: now, calendar: calendar)

        let summaries = history.daySummaries(for: id, now: now, calendar: calendar)
        let todayIndex = summaries.count - 1
        let yesterdayIndex = todayIndex - 1
        let emptyIndex = yesterdayIndex - 1
        let chunk = history.samplesByDayIndex(
            for: id,
            days: [
                emptyIndex: summaries[emptyIndex].start,
                yesterdayIndex: summaries[yesterdayIndex].start,
                todayIndex: summaries[todayIndex].start
            ],
            now: now,
            calendar: calendar
        )

        XCTAssertEqual(chunk[emptyIndex], [])
        XCTAssertEqual(chunk[yesterdayIndex]?.map(\.value), ["1", "2"])
        XCTAssertEqual(chunk[todayIndex]?.map(\.value), ["3"])
        XCTAssertEqual(chunk.count, 3)
    }

    func testCopyTextUsesStatusLabelsAndNeverExposesImageURLs() {
        let number = MetricHistorySample(at: now, kind: .content, value: "10")
        let good = MetricHistorySample(at: now, kind: .status, value: MetricHistorySample.statusGood)
        let bad = MetricHistorySample(at: now, kind: .status, value: MetricHistorySample.statusBad)
        let image = MetricHistorySample(at: now, kind: .image, value: "https://example.com/a.png")

        XCTAssertEqual(number.copyText(goodLabel: "Good", badLabel: "Bad"), "10")
        XCTAssertEqual(good.copyText(goodLabel: "Good", badLabel: "Bad"), "Good")
        XCTAssertEqual(bad.copyText(goodLabel: "Good", badLabel: "Bad"), "Bad")
        XCTAssertNil(image.copyText(goodLabel: "Good", badLabel: "Bad"))
    }

    func testRequestChangeResetsHistoryAndTitleChangeDoesNot() {
        let original = metric(result: "10", at: now)
        var renamed = original
        renamed.title = "Other"
        XCTAssertFalse(MetricHistoryStore.shouldReset(existing: original, incoming: renamed))

        var edited = original
        edited.request = RequestData(headers: [:], method: "GET", url: URL(string: "https://example.com/other")!)
        XCTAssertTrue(MetricHistoryStore.shouldReset(existing: original, incoming: edited))
    }

    func testFormDefaultsDoNotResetHistory() {
        let original = metric(result: "10", at: now)
        var formSave = original
        formSave.request = RequestData(
            headers: [:],
            method: "GET",
            url: URL(string: "https://example.com/value")!,
            timeout: 30
        )
        formSave.formatter = MetricValueFormatter(format: .none, length: 0)
        formSave.rules = ParseRules(parseRules: "", type: .none, value: "", caseSensitive: false)

        XCTAssertFalse(MetricHistoryStore.shouldReset(existing: original, incoming: formSave))
        XCTAssertFalse(MetricHistoryStore.shouldReset(existing: formSave, incoming: original))
    }

    func testEmptyContentIsNotRecorded() {
        let id = UUID()
        history.recordIfChanged(metric(id: id, result: "", at: date(day: 25, hour: 9)), now: now, calendar: calendar)
        XCTAssertTrue(samples(for: id).isEmpty)
    }

    func testSeedCurrentValueWritesCachedValueAfterFailedRefresh() {
        let id = UUID()
        let stale = metric(
            id: id,
            result: "42",
            refreshFailed: true,
            at: date(day: 25, hour: 9)
        )
        history.recordIfChanged(stale, now: now, calendar: calendar)
        XCTAssertTrue(samples(for: id).isEmpty)

        history.seedCurrentValue(stale, now: now, calendar: calendar)
        XCTAssertEqual(samples(for: id).map(\.value), ["42"])
    }

    func testSeedHistoryFromLibraryFillsMissingPoints() {
        let suite = "AnyMetrics.MetricHistoryTests.seed.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = MetricStore(defaults: defaults, key: "metrics", history: history)
        let id = UUID()
        var stored = metric(id: id, result: "77", at: date(day: 25, hour: 8))
        stored.refreshFailed = true
        // Write like a library loaded from disk — no history side effect.
        store.metrics = [id: stored]
        XCTAssertTrue(samples(for: id).isEmpty)

        store.history.seedCurrentValue(stored, now: now, calendar: calendar)
        XCTAssertEqual(samples(for: id).map(\.value), ["77"])
    }

    func testAddMetricSeedsHistoryAndRefreshKeepsOnlyChanges() {
        let suite = "AnyMetrics.MetricHistoryTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = MetricStore(defaults: defaults, key: "metrics", history: history)
        let id = UUID()
        // Fixture dates are in Nov 2026; pass the same `now` into history so retention
        // does not prune against the real clock.
        let stored = metric(id: id, result: "10", at: date(day: 25, hour: 8))
        store.metrics = [id: stored]
        history.recordIfChanged(stored, now: now, calendar: calendar)

        XCTAssertEqual(samples(for: id).map(\.value), ["10"])

        history.recordIfChanged(metric(id: id, result: "10", at: date(day: 25, hour: 9)), now: now, calendar: calendar)
        history.recordIfChanged(metric(id: id, result: "10", at: date(day: 25, hour: 10)), now: now, calendar: calendar)
        history.recordIfChanged(metric(id: id, result: "11", at: date(day: 25, hour: 11)), now: now, calendar: calendar)
        history.recordIfChanged(
            metric(id: id, result: "12", refreshFailed: true, at: date(day: 25, hour: 12)),
            now: now,
            calendar: calendar
        )

        XCTAssertEqual(samples(for: id).map(\.value), ["10", "11"])
        store.removeMetric(id: id)
        XCTAssertTrue(samples(for: id).isEmpty)
    }

    func testSaveRefreshRecordsOnlyAChangedValue() {
        let suite = "AnyMetrics.MetricHistoryTests.legacy.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = MetricStore(defaults: defaults, key: "metrics", history: history)
        let id = UUID()
        let stored = metric(id: id, result: "10", at: date(day: 25, hour: 8))
        store.metrics = [id: stored]
        history.recordIfChanged(stored, now: now, calendar: calendar)

        history.recordIfChanged(metric(id: id, result: "10", at: date(day: 25, hour: 9)), now: now, calendar: calendar)
        history.recordIfChanged(metric(id: id, result: "10", at: date(day: 25, hour: 10)), now: now, calendar: calendar)
        history.recordIfChanged(metric(id: id, result: "11", at: date(day: 25, hour: 11)), now: now, calendar: calendar)
        history.recordIfChanged(
            metric(id: id, result: "12", refreshFailed: true, at: date(day: 25, hour: 12)),
            now: now,
            calendar: calendar
        )

        XCTAssertEqual(samples(for: id).map(\.value), ["10", "11"])
        store.removeMetric(id: id)
        XCTAssertTrue(samples(for: id).isEmpty)
    }

    private var now: Date { date(day: 25, hour: 15) }

    private func samples(for id: UUID) -> [MetricHistorySample] {
        history.days(for: id, now: now, calendar: calendar).flatMap(\.samples)
    }

    private func date(day: Int, hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    private func metric(
        id: UUID = UUID(),
        result: String = "",
        type: TypeMetric = .json,
        resultKind: MetricResultKind = .content,
        resultImagePath: String? = nil,
        resultWithError: Bool = false,
        refreshFailed: Bool = false,
        url: String = "https://example.com/value",
        at: Date
    ) -> Metric {
        Metric(
            id: id,
            title: "Price",
            measure: "USD",
            type: type,
            resultKind: resultKind,
            result: result,
            resultImagePath: resultImagePath,
            resultWithError: resultWithError,
            refreshFailed: refreshFailed,
            request: RequestData(headers: [:], method: "GET", url: URL(string: url)!),
            updated: at
        )
    }

    private func solidPNG(color: UIColor) -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4))
        let image = renderer.image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        return image.pngData()!
    }
}
