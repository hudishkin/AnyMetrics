import XCTest
import AnyMetricsShared

final class StaleMetricTests: XCTestCase {

    func testLockScreenUsesAsteriskInsteadOfTheWord() {
        var metric = sample(result: "12000", refreshFailed: true, updated: Date().addingTimeInterval(-3600))

        XCTAssertTrue(MetricDisplayHelpers.showsStaleValue(for: metric))
        XCTAssertEqual(
            MetricDisplayHelpers.lockScreenValue(metric.result, isStale: true),
            "12000*"
        )
        XCTAssertEqual(MetricDisplayHelpers.lockScreenValue("12000", isStale: false), "12000")
        XCTAssertEqual(MetricDisplayHelpers.lockScreenValue("", isStale: true), "*")

        metric.refreshFailed = false
        XCTAssertFalse(MetricDisplayHelpers.showsStaleValue(for: metric))
    }

    func testEmptyFailedRefreshIsAnErrorNotAStaleValue() {
        let metric = sample(result: "", refreshFailed: true, updated: Date().addingTimeInterval(-60))
        XCTAssertFalse(MetricDisplayHelpers.showsStaleValue(for: metric))
        XCTAssertTrue(MetricDisplayHelpers.showsStaleUpdate(for: metric))
    }

    func testStatusKeepsLastVerdictAndIsMarkedStale() {
        let metric = Metric(
            id: UUID(),
            title: "API",
            measure: "",
            type: .checkStatus,
            result: "",
            resultWithError: false,
            refreshFailed: true,
            updated: Date().addingTimeInterval(-120)
        )
        XCTAssertTrue(MetricDisplayHelpers.showsStaleValue(for: metric))
        XCTAssertEqual(
            MetricDisplayHelpers.valueString(for: metric, goodLabel: "Good", badLabel: "Bad"),
            "Good"
        )
    }

    func testFreshSuccessIsShownWithoutAnotherFetch() {
        let interval = 900
        let fresh = sample(
            result: "10",
            refreshFailed: false,
            updated: Date().addingTimeInterval(-30),
            interval: interval
        )
        XCTAssertTrue(fresh.isReadyForWidgetDisplay())

        let stillFresh = sample(
            result: "10",
            refreshFailed: false,
            updated: Date().addingTimeInterval(-240),
            interval: interval
        )
        XCTAssertTrue(stillFresh.isReadyForWidgetDisplay())

        let due = sample(
            result: "10",
            refreshFailed: false,
            updated: Date().addingTimeInterval(-TimeInterval(interval)),
            interval: interval
        )
        XCTAssertFalse(due.isReadyForWidgetDisplay())

        let failed = sample(
            result: "10",
            refreshFailed: true,
            updated: Date().addingTimeInterval(-5),
            interval: interval
        )
        XCTAssertFalse(failed.isReadyForWidgetDisplay())
    }

    func testSlowerFailureDoesNotReplaceANewerSuccess() {
        let id = UUID()
        let success = sample(
            id: id,
            result: "42",
            refreshFailed: false,
            updated: Date()
        )
        let failure = sample(
            id: id,
            result: "41",
            refreshFailed: true,
            updated: Date().addingTimeInterval(-20)
        )

        XCTAssertTrue(MetricStore.shouldKeepStored(success, insteadOf: failure))
        XCTAssertFalse(MetricStore.shouldKeepStored(failure, insteadOf: success))
    }

    func testDuplicateKeepsRequestAndGetsANewId() {
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        let original = Metric(
            id: UUID(),
            title: "Bitcoin",
            measure: "USD",
            type: .json,
            result: "64000",
            request: RequestData(
                headers: ["Authorization": "Bearer secret"],
                method: "GET",
                url: URL(string: "https://example.com/price")!
            ),
            rules: ParseRules(parseRules: "bpi.USD.rate", type: .none),
            created: created,
            updated: created,
            interval: 900
        )

        let copy = original.duplicated()

        XCTAssertNotEqual(copy.id, original.id)
        XCTAssertEqual(copy.title, original.title)
        XCTAssertEqual(copy.request, original.request)
        XCTAssertEqual(copy.rules, original.rules)
        XCTAssertEqual(copy.result, original.result)
        XCTAssertEqual(copy.created, created.addingTimeInterval(1))
        XCTAssertEqual(original.request?.headers["Authorization"], "Bearer secret")
    }

    func testCurrentFailureMarksCachedValueStaleWithoutChangingTime() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = MetricStore(defaults: defaults, key: "metrics")
        let success = sample(result: "42", refreshFailed: false, updated: Date())
        store.metrics = [success.id: success]
        var failed = success
        failed.markRefreshFailed()
        let stale = store.saveRefresh(failed)
        XCTAssertTrue(stale.refreshFailed)
        XCTAssertEqual(stale.result, "42")
        XCTAssertEqual(stale.updated, success.updated)
        XCTAssertEqual(store.metrics[success.id]?.refreshFailed, true)
        XCTAssertFalse(store.saveRefresh(success).refreshFailed)
        store.removeMetric(id: success.id)
    }

    func testDuplicatePreservesAutomaticPaletteAfterReload() throws {
        let original = sample(result: "42", refreshFailed: false, updated: Date())
        let copy = original.duplicated()
        let palette = try XCTUnwrap(copy.widgetAppearance?.automaticPaletteIndex)
        let reloaded = try JSONDecoder().decode(Metric.self, from: JSONEncoder().encode(copy))
        XCTAssertEqual(reloaded.widgetAppearance?.automaticPaletteIndex, palette)
        XCTAssertEqual(reloaded.duplicated().widgetAppearance?.automaticPaletteIndex, palette)
        XCTAssertEqual(original.duplicated().widgetAppearance?.automaticPaletteIndex, palette)
    }

    func testSaveRefreshKeepsTheNewerValue() {
        let suiteName = "AnyMetrics.StaleMetricTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = MetricStore(defaults: defaults, key: "metrics")

        let id = UUID()
        let success = sample(id: id, result: "42", refreshFailed: false, updated: Date())
        store.addMetric(metric: success)

        let failure = sample(
            id: id,
            result: "41",
            refreshFailed: true,
            updated: success.updated!.addingTimeInterval(-20)
        )
        let saved = store.saveRefresh(failure)

        XCTAssertEqual(saved.result, "42")
        XCTAssertFalse(saved.refreshFailed)
        XCTAssertEqual(store.metrics[id]?.result, "42")
    }

    func testSaveRefreshDoesNotRestoreRemovedMetric() {
        let suiteName = "AnyMetrics.StaleMetricTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = MetricStore(defaults: defaults, key: "metrics")

        let id = UUID()
        let metric = sample(id: id, result: "42", refreshFailed: false, updated: Date())
        store.addMetric(metric: metric)
        store.removeFromLibrary(id: id)

        let saved = store.saveRefresh(metric)

        XCTAssertEqual(saved.result, "42")
        XCTAssertNil(store.metrics[id])
    }

    func testRemoveFromLibraryKeepsTheOtherMetrics() {
        let suiteName = "AnyMetrics.StaleMetricTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = MetricStore(defaults: defaults, key: "metrics")

        let kept = sample(result: "1", refreshFailed: false, updated: Date())
        let hidden = sample(result: "2", refreshFailed: false, updated: Date())
        store.addMetric(metric: kept)
        store.addMetric(metric: hidden)
        store.removeFromLibrary(id: hidden.id)

        XCTAssertEqual(store.metrics[kept.id]?.result, "1")
        XCTAssertNil(store.metrics[hidden.id])
    }

    func testPhaseOffsetIsStableAndInsideInterval() {
        let id = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        let interval: TimeInterval = 900

        let first = WidgetRefreshSchedule.phaseOffset(metricId: id, interval: interval)
        let second = WidgetRefreshSchedule.phaseOffset(metricId: id, interval: interval)

        XCTAssertEqual(first, second)
        XCTAssertGreaterThanOrEqual(first, 0)
        XCTAssertLessThan(first, interval)
    }

    func testUUIDsWithSharedPrefixLandOnDifferentPhases() {
        let first = UUID(uuidString: "AABBCCDD-0000-0000-0000-000000000001")!
        let second = UUID(uuidString: "AABBCCDD-0000-0000-0000-000000000002")!
        let interval: TimeInterval = 900

        XCTAssertNotEqual(
            WidgetRefreshSchedule.phaseOffset(metricId: first, interval: interval),
            WidgetRefreshSchedule.phaseOffset(metricId: second, interval: interval)
        )
    }

    func testSameMetricInDifferentFamiliesLandsOnDifferentPhases() {
        let id = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        let interval: TimeInterval = 900

        XCTAssertNotEqual(
            WidgetRefreshSchedule.phaseOffset(metricId: id, interval: interval, family: "systemSmall"),
            WidgetRefreshSchedule.phaseOffset(metricId: id, interval: interval, family: "accessoryCircular")
        )
    }

    func testSteadyStateKeepsExactIntervalAndRecoversAfterLateWake() {
        let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let interval: TimeInterval = 900

        let first = WidgetRefreshSchedule.nextRefresh(from: start, interval: interval, metricId: id)
        let firstDelay = first.timeIntervalSince(start)
        XCTAssertGreaterThanOrEqual(firstDelay, interval / 2)
        XCTAssertLessThanOrEqual(firstDelay, interval * 1.5)

        let second = WidgetRefreshSchedule.nextRefresh(from: first, interval: interval, metricId: id)
        XCTAssertEqual(second.timeIntervalSince(first), interval, accuracy: 0.001)

        // System wakes 2 minutes late; the following slot stays locked to the same phase.
        let third = WidgetRefreshSchedule.nextRefresh(
            from: second.addingTimeInterval(120),
            interval: interval,
            metricId: id
        )
        XCTAssertEqual(third.timeIntervalSince(second), interval, accuracy: 0.001)
    }

    func testTwoMetricsKeepConstantPhaseGapWithoutDrifting() {
        let start = Date(timeIntervalSince1970: 1_700_000_123)
        let interval: TimeInterval = 900
        let firstId = UUID(uuidString: "AABBCCDD-0000-0000-0000-000000000001")!
        let secondId = UUID(uuidString: "AABBCCDD-0000-0000-0000-000000000002")!

        var firstTime = WidgetRefreshSchedule.nextRefresh(from: start, interval: interval, metricId: firstId)
        var secondTime = WidgetRefreshSchedule.nextRefresh(from: start, interval: interval, metricId: secondId)
        let expectedGap = (secondTime.timeIntervalSince(firstTime).truncatingRemainder(dividingBy: interval) + interval)
            .truncatingRemainder(dividingBy: interval)
        XCTAssertGreaterThan(expectedGap, 0)

        for _ in 0..<10 {
            firstTime = WidgetRefreshSchedule.nextRefresh(from: firstTime, interval: interval, metricId: firstId)
            secondTime = WidgetRefreshSchedule.nextRefresh(from: secondTime, interval: interval, metricId: secondId)
            let gap = (secondTime.timeIntervalSince(firstTime).truncatingRemainder(dividingBy: interval) + interval)
                .truncatingRemainder(dividingBy: interval)
            XCTAssertEqual(gap, expectedGap, accuracy: 0.001)
        }
    }

    func testClipboardCopiesStoredTextForEveryContentType() {
        let cases: [(TypeMetric, String)] = [
            (.json, "64000"),
            (.web, "Headline"),
            (.csv, "12"),
            (.rss, "Feed item"),
            (.atom, "Entry"),
            (.xml, "3.1"),
        ]
        for (type, value) in cases {
            let metric = Metric(
                id: UUID(),
                title: "T",
                measure: "USD",
                type: type,
                result: value
            )
            XCTAssertEqual(
                clipboard(metric),
                .text(value),
                "\(type.rawValue) should copy the stored value, not the measure"
            )
        }
    }

    func testStatusHasNoVerdictBeforeFirstMeasurement() {
        var metric = Metric(id: UUID(), title: "API", measure: "", type: .checkStatus)
        XCTAssertEqual(clipboard(metric), .text("N/A"))
        metric.markRefreshFailed()
        XCTAssertEqual(clipboard(metric), .text("Error"))
    }

    func testClipboardCopiesStatusLabelsInsteadOfTheEmptyResult() {
        let good = Metric(
            id: UUID(),
            title: "API",
            measure: "",
            type: .checkStatus,
            result: "",
            resultWithError: false,
            updated: Date()
        )
        var bad = good
        bad.resultWithError = true

        XCTAssertEqual(clipboard(good), .text("Good"))
        XCTAssertEqual(clipboard(bad), .text("Bad"))
    }

    func testClipboardCopiesRuleVerdictNotTheParsedText() {
        let metric = Metric(
            id: UUID(),
            title: "Health",
            measure: "",
            type: .json,
            result: "200",
            rules: ParseRules(type: .equal, value: "200"),
            updated: Date()
        )
        XCTAssertEqual(clipboard(metric), .text("Good"))
    }

    func testClipboardCopiesEmptyAndErrorLabelsWhenThereIsNoValue() {
        let empty = sample(result: "", refreshFailed: false, updated: nil)
        XCTAssertEqual(clipboard(empty), .text("N/A"))

        let failed = sample(result: "", refreshFailed: true, updated: Date())
        XCTAssertEqual(clipboard(failed), .text("Error"))
    }

    func testClipboardKeepsTheLastNumberAfterAFailedRefresh() {
        let metric = sample(result: "12000", refreshFailed: true, updated: Date())
        XCTAssertEqual(clipboard(metric), .text("12000"))
    }

    func testClipboardCopiesTheImageFileInsteadOfThePlaceholder() {
        let metric = Metric(
            id: UUID(),
            title: "Photo",
            measure: "",
            type: .web,
            resultKind: .image,
            result: "",
            resultImagePath: "photo.jpg"
        )
        XCTAssertEqual(
            clipboard(metric, imageExists: { $0 == "photo.jpg" }),
            .image(relativePath: "photo.jpg")
        )
    }

    func testClipboardCopiesErrorWhenTheImageFileIsMissing() {
        let missing = Metric(
            id: UUID(),
            title: "Photo",
            measure: "",
            type: .web,
            resultKind: .image,
            resultImagePath: "missing.jpg"
        )
        XCTAssertEqual(clipboard(missing, imageExists: { _ in false }), .text("Error"))

        let neverFetched = Metric(
            id: UUID(),
            title: "Photo",
            measure: "",
            type: .json,
            resultKind: .image
        )
        XCTAssertEqual(clipboard(neverFetched, imageExists: { _ in false }), .text("N/A"))
    }

    func testInvalidIntervalsReturnZeroPhaseAndDoNotCrash() {
        let id = UUID()
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        XCTAssertEqual(WidgetRefreshSchedule.phaseOffset(metricId: id, interval: 0), 0)
        XCTAssertEqual(WidgetRefreshSchedule.phaseOffset(metricId: id, interval: -60), 0)
        XCTAssertEqual(WidgetRefreshSchedule.phaseOffset(metricId: id, interval: .nan), 0)
        XCTAssertEqual(WidgetRefreshSchedule.phaseOffset(metricId: id, interval: .infinity), 0)
        XCTAssertEqual(WidgetRefreshSchedule.nextRefresh(from: now, interval: .nan, metricId: id), now)
        XCTAssertEqual(WidgetRefreshSchedule.nextRefresh(from: now, interval: 0, metricId: id), now)
    }

    private func clipboard(
        _ metric: Metric,
        imageExists: @escaping (String) -> Bool = { _ in false }
    ) -> MetricClipboardValue {
        MetricDisplayHelpers.clipboardValue(
            for: metric,
            goodLabel: "Good",
            badLabel: "Bad",
            emptyLabel: "N/A",
            errorLabel: "Error",
            imageExists: imageExists
        )
    }

    private func sample(
        id: UUID = UUID(),
        result: String,
        refreshFailed: Bool,
        updated: Date?,
        interval: Int? = 900
    ) -> Metric {
        Metric(
            id: id,
            title: "Load",
            measure: "ms",
            type: .json,
            result: result,
            refreshFailed: refreshFailed,
            updated: updated,
            interval: interval
        )
    }
}
