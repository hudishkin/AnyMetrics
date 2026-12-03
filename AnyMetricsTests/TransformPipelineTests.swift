import XCTest
import AnyMetricsShared

final class TransformPipelineTests: XCTestCase {
    func testCountAfterFilterTimeToday() throws {
        let clock = ISO8601DateFormatter().date(from: "2026-11-29T15:00:00Z")!
        let data: [String: Any] = [
            "events": [
                ["publishedAt": "2026-11-29T08:00:00Z"],
                ["publishedAt": "2026-11-28T08:00:00Z"],
            ],
        ]
        let pipeline = TransformPipeline(
            schemaVersion: 2,
            extract: .init(path: "events"),
            transforms: [
                .filterTime(field: "publishedAt", window: .today, timezone: "UTC"),
                .count,
            ]
        )
        let result = TransformPipelineEvaluator.evaluate(data: data, pipeline: pipeline, clock: clock)
        guard case .value(let text) = result else {
            return XCTFail("expected value, got \(result)")
        }
        XCTAssertEqual(text, "1")
    }

    func testArithmeticDivide() throws {
        let data: [String: Any] = ["volume": 40, "capacity": 80]
        let pipeline = TransformPipeline(
            schemaVersion: 2,
            transforms: [.arithmetic(expression: .divide, left: "volume", right: "capacity")]
        )
        let result = TransformPipelineEvaluator.evaluate(data: data, pipeline: pipeline)
        guard case .value(let text) = result else {
            return XCTFail("expected value, got \(result)")
        }
        let value = try XCTUnwrap(Double(text))
        XCTAssertEqual(value, 0.5, accuracy: 0.0001)
    }

    func testDivisionByZeroFails() {
        let data: [String: Any] = ["volume": 40, "capacity": 0]
        let pipeline = TransformPipeline(
            schemaVersion: 2,
            transforms: [.arithmetic(expression: .divide, left: "volume", right: "capacity")]
        )
        let result = TransformPipelineEvaluator.evaluate(data: data, pipeline: pipeline)
        guard case .failed(let code, _) = result else {
            return XCTFail("expected failure")
        }
        XCTAssertEqual(code, "TRANSFORM_FAILED")
    }

    func testPercentageChange() throws {
        let data: [String: Any] = ["from": 100, "to": 120]
        let pipeline = TransformPipeline(
            schemaVersion: 2,
            transforms: [.percentageChange(from: "from", to: "to")]
        )
        let result = TransformPipelineEvaluator.evaluate(data: data, pipeline: pipeline)
        guard case .value(let text) = result else {
            return XCTFail("expected value")
        }
        let value = try XCTUnwrap(Double(text))
        XCTAssertEqual(value, 20, accuracy: 0.0001)
    }

    func testPipelineCodableRoundTrip() throws {
        let pipeline = TransformPipeline(
            schemaVersion: 2,
            extract: .init(path: "rows"),
            transforms: [
                .filterTime(field: "publishedAt", window: .thisWeek, timezone: "Europe/Berlin"),
                .count,
            ]
        )
        let data = try JSONEncoder().encode(pipeline)
        let decoded = try JSONDecoder().decode(TransformPipeline.self, from: data)
        XCTAssertEqual(decoded, pipeline)
    }
}

final class DynamicURLTests: XCTestCase {
    func testTodayAndYesterdaySubstitution() {
        let clock = ISO8601DateFormatter().date(from: "2026-11-29T12:00:00Z")!
        let tz = TimeZone(identifier: "UTC")!
        let resolved = DynamicURL.resolve(
            "https://example.com/data?day={today}&prev={yesterday}&compact={date:yyyyMMdd}",
            timezone: tz,
            clock: clock
        )
        XCTAssertEqual(resolved, "https://example.com/data?day=2026-11-29&prev=2026-11-28&compact=20261129")
    }

    func testLeavesStaticURLUntouched() {
        let url = "https://api.github.com/repos/vercel/next.js"
        XCTAssertEqual(DynamicURL.resolve(url), url)
        XCTAssertFalse(DynamicURL.containsDynamicToken(url))
    }
}

final class FeedFormatsTests: XCTestCase {
    func testCSVToRows() throws {
        let csv = """
        name,value
        a,1
        b,2
        """
        let data = Data(csv.utf8)
        let object = try FeedFormats.jsonObject(from: data, kind: .csv)
        let rows = try XCTUnwrap(object["rows"] as? [[String: String]])
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0]["name"], "a")
        XCTAssertEqual(rows[1]["value"], "2")
    }

    func testRSSItems() throws {
        let rss = """
        <?xml version="1.0"?>
        <rss version="2.0"><channel>
          <item><title>One</title><pubDate>Sat, 29 Nov 2026 10:00:00 GMT</pubDate></item>
          <item><title>Two</title><pubDate>Fri, 28 Nov 2026 10:00:00 GMT</pubDate></item>
        </channel></rss>
        """
        let object = try FeedFormats.jsonObject(from: Data(rss.utf8), kind: .rss)
        let items = try XCTUnwrap(object["items"] as? [[String: String]])
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0]["title"], "One")
    }

    func testCSVPlusPipelineSum() throws {
        let csv = """
        name,value
        a,10
        b,30
        """
        let object = try FeedFormats.jsonObject(from: Data(csv.utf8), kind: .csv)
        let pipeline = TransformPipeline(
            schemaVersion: 2,
            extract: .init(path: "rows"),
            transforms: [.sum(field: "value")]
        )
        let result = TransformPipelineEvaluator.evaluate(data: object, pipeline: pipeline)
        guard case .value(let text) = result else {
            return XCTFail("expected value")
        }
        XCTAssertEqual(text, "40")
    }
}

final class RuntimeCapabilitiesTests: XCTestCase {
    func testCurrentProfileIsSchemaV2() {
        XCTAssertEqual(RuntimeCapabilities.current.schemaVersion, 2)
        XCTAssertTrue(RuntimeCapabilities.current.transforms.contains("filterTime"))
        XCTAssertTrue(RuntimeCapabilities.current.formats.contains("csv"))
        XCTAssertTrue(RuntimeCapabilities.current.dynamicDateParams)
    }
}
