import XCTest
import SwiftyJSON
@testable import AnyMetricsShared

final class DocumentPathTests: XCTestCase {

    func testBasicNavigation() {
        let json = JSON([
            "data": ["items": ["apple", "google", "facebook"]]
        ])
        XCTAssertEqual(DocumentPath.resolve("data.items.1", in: json), "google")
        XCTAssertEqual(DocumentPath.resolve("data.items.0", in: json), "apple")
    }

    func testAggregatesAndSelectors() {
        let json = JSON([
            "users": [
                ["name": "Alice", "age": 25],
                ["name": "Bob", "age": 30],
                ["name": "Charlie", "age": 35],
            ]
        ])
        XCTAssertEqual(DocumentPath.resolve("users.*+.age", in: json), "90")
        XCTAssertEqual(DocumentPath.resolve("users.*avg.age", in: json), "30")
        XCTAssertEqual(DocumentPath.resolve("users.*first.name", in: json), "Alice")
        XCTAssertEqual(DocumentPath.resolve("users.*last.name", in: json), "Charlie")
        XCTAssertEqual(DocumentPath.resolve("users.*count", in: json), "3")
    }

    func testFilters() {
        let json = JSON([
            "servers": [
                ["name": "s1", "status": "online", "cpu": 45],
                ["name": "s2", "status": "offline", "cpu": 90],
                ["name": "s3", "status": "online", "cpu": 72],
            ]
        ])
        XCTAssertEqual(DocumentPath.resolve("servers.*[status=online].*count", in: json), "2")
        XCTAssertEqual(DocumentPath.resolve("servers.*[cpu>50].*last.name", in: json), "s3")
    }

    func testQuotedKeysWithDotsAndSpaces() {
        let json = JSON([
            "rows": [
                ["Price (USD)": "12.5", "foo.bar": "nested"]
            ]
        ])
        XCTAssertEqual(DocumentPath.resolve("rows.0.\"Price (USD)\"", in: json), "12.5")
        XCTAssertEqual(DocumentPath.resolve("rows.0.\"foo.bar\"", in: json), "nested")
    }

    /// Same file as tests/fixtures/document-path-parity.json in AnyMetricsAPI; keep both copies identical.
    func testParityWithServer() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/document-path-parity.json")
        let cases = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: String]])
        XCTAssertFalse(cases.isEmpty)
        for item in cases {
            let body = Data(item["body"]!.utf8)
            let actual = (try? JSON(data: body, options: .fragmentsAllowed))?.parseValue(by: item["rules"]!)
                ?? String(decoding: body, as: UTF8.self)
            XCTAssertEqual(actual, item["expected"], item["name"]!)
        }
    }

    /// Same file as tests/fixtures/response-parser-parity.json on the server; keep both copies identical.
    func testResponseParserParityWithServer() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/response-parser-parity.json")
        let cases = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
        XCTAssertFalse(cases.isEmpty)
        for item in cases {
            let name = item["name"] as! String
            let type = TypeMetric(rawValue: item["type"] as! String)!
            let formatter = MetricValueFormatter(
                format: MetricFormatterType(rawValue: item["format"] as? String ?? "none") ?? .none,
                length: item["length"] as? Int,
                fraction: item["fraction"] as? Int
            )
            let rules = ParseRules(
                parseRules: item["parseRules"] as? String,
                type: ParseRules.RuleType(rawValue: item["ruleType"] as? String ?? "none") ?? .none,
                value: item["ruleValue"] as? String,
                caseSensitive: item["caseSensitive"] as? Bool ?? false
            )
            let parser = MetricResponseParser(type: type, formatter: formatter, rules: rules)
            let actual: String
            switch try? parser.parse(Data((item["body"] as! String).utf8)) {
            case .value(let value): actual = "V:\(value)"
            case .status(let status): actual = "S:\(status)"
            case .image, nil: actual = "FAILED"
            }
            XCTAssertEqual(actual, item["expected"] as? String, name)
        }
    }

    func testDigitKeyOnObject() {
        let json = JSON(["data": ["2026": ["total_deaths": ["16"]]]])
        XCTAssertEqual(DocumentPath.resolve("data.2026.total_deaths.0", in: json), "16")
        XCTAssertEqual(DocumentPath.resolve("data.\"2026\".total_deaths.0", in: json), "16")
    }

    func testQuotedKeyWithEscapedQuote() {
        let json = JSON(["say \"hi\"": "ok"])
        XCTAssertEqual(DocumentPath.resolve("\"say \"\"hi\"\"\"", in: json), "ok")
    }

    func testSplitAndEscapeRoundTrip() {
        XCTAssertEqual(DocumentPath.split("rows.0.value"), ["rows", "0", "value"])
        XCTAssertEqual(DocumentPath.split("rows.0.\"Price (USD)\""), ["rows", "0", "Price (USD)"])
        XCTAssertEqual(DocumentPath.split("root.\"foo.bar\".#text"), ["root", "foo.bar", "#text"])

        XCTAssertTrue(DocumentPath.needsQuoting("Price (USD)"))
        XCTAssertTrue(DocumentPath.needsQuoting("foo.bar"))
        XCTAssertTrue(DocumentPath.needsQuoting("0"))
        XCTAssertFalse(DocumentPath.needsQuoting("value"))

        XCTAssertEqual(DocumentPath.append("rows.0", segment: "Price (USD)"), "rows.0.\"Price (USD)\"")
        XCTAssertEqual(DocumentPath.appendIndex("rows", index: 2), "rows.2")
    }

    func testJSONValueParserUsesDocumentPath() {
        let json = JSON(["a": ["b": 1]])
        XCTAssertEqual(json.parseValue(by: "a.b"), "1")
    }

    func testPathBuilderQuotesUnsafeKeys() {
        let text = """
        {
          "Price (USD)" : 10,
          "foo.bar" : "x"
        }
        """
        let targets = ParseRulePathBuilder.tapTargets(in: text, type: .json)
        let rules = Set(targets.map(\.parseRule))
        XCTAssertTrue(rules.contains("\"Price (USD)\""))
        XCTAssertTrue(rules.contains("\"foo.bar\""))
    }

    func testCSVProjectionWithDocumentPath() throws {
        let csv = """
        name,Price (USD)
        a,10
        b,30
        """
        let object = try FeedFormats.jsonObject(from: Data(csv.utf8), kind: .csv)
        let json = JSON(object)
        XCTAssertEqual(DocumentPath.resolve("rows.0.name", in: json), "a")
        XCTAssertEqual(DocumentPath.resolve("rows.1.\"Price (USD)\"", in: json), "30")
        XCTAssertEqual(DocumentPath.resolve("rows.*+.\"Price (USD)\"", in: json), "40")
        XCTAssertEqual(DocumentPath.resolve("rows.*count", in: json), "2")
    }

    func testCSVEmptyAndDuplicateHeaders() throws {
        let csv = """
        name,,name
        a,1,b
        """
        let object = try FeedFormats.jsonObject(from: Data(csv.utf8), kind: .csv)
        let rows = try XCTUnwrap(object["rows"] as? [[String: String]])
        XCTAssertEqual(rows[0]["name"], "a")
        XCTAssertEqual(rows[0]["column1"], "1")
        XCTAssertEqual(rows[0]["name_2"], "b")
    }

    func testXMLProjectionAttributesAndText() throws {
        let xml = """
        <?xml version="1.0"?>
        <catalog>
          <book id="b1">Hello</book>
          <book id="b2">World</book>
        </catalog>
        """
        let object = try FeedFormats.jsonObject(from: Data(xml.utf8), kind: .xml)
        let json = JSON(object)
        XCTAssertEqual(DocumentPath.resolve("root.catalog.book.0.@attributes.id", in: json), "b1")
        XCTAssertEqual(DocumentPath.resolve("root.catalog.book.1.#text", in: json), "World")
    }

    func testRSSProjectionPath() throws {
        let rss = """
        <?xml version="1.0"?>
        <rss version="2.0"><channel>
          <item><title>One</title><link>https://example.com</link></item>
        </channel></rss>
        """
        let object = try FeedFormats.jsonObject(from: Data(rss.utf8), kind: .rss)
        let json = JSON(object)
        XCTAssertEqual(DocumentPath.resolve("items.0.title", in: json), "One")
        XCTAssertEqual(DocumentPath.resolve("items.0.link", in: json), "https://example.com")
        XCTAssertEqual(DocumentPath.resolve("items.*count", in: json), "1")
    }
}
