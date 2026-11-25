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
