import XCTest
import SwiftyJSON
import SwiftSoup
@testable import AnyMetricsShared

final class DocumentPathTests: XCTestCase {
    func testDirectParsersResolveStrictPathsAndTextOperations() throws {
        let data = Data(#"{"rates":[{"currency":"USD","rate":1},{"currency":"EUR","rate":0.93}],"rows":[{"series.id":"A.2","price":"-12.5 kg"}]}"#.utf8)
        let json = try JSON(data: data)
        let document = try MetricResponseDocument(data: data, type: .json)
        for (path, expected) in [
            ("rates.*[currency=EUR].*one.rate", "0.93"),
            (#"rows.*["series.id"="A.2"].*one.price | leadingNumber"#, "-12.5")
        ] {
            XCTAssertEqual(DocumentPath.resolve(path, in: json), expected)
            XCTAssertEqual(DocumentPath.resolveIfPresent(path, in: json), expected)
            XCTAssertEqual(json.parseValue(by: path), expected)
            let result = try document.evaluate(rules: .init(parseRules: path, type: .equal, value: expected),
                                               formatter: .default, pipeline: nil)
            guard case .status(true) = result else { return XCTFail("Comparison must use the extracted value") }
        }
    }

    func testDirectParsersDoNotFallBackOnAmbiguousOrMalformedRules() throws {
        let json = try JSON(data: Data(#"{"rows":[{"id":"A"},{"id":"A"},{"id":3}],"note":"v1.2.3 and v4.5.6"}"#.utf8))
        for path in [
            "rows.*[id=A].*one.id", "rows.*[id=3].*one.id", "rows.*[id=B].*one.id",
            "rows.*[id!=A].*one.id", "rows.*one.id", "rows.*[id=\"A].*one.id",
            "note | version", "note | unknown", "note | version | leadingNumber"
        ] {
            XCTAssertNil(DocumentPath.resolveIfPresent(path, in: json), path)
            XCTAssertNil(json.parseValue(by: path), path)
            XCTAssertEqual(DocumentPath.resolve(path, in: json), "null", path)
        }
        XCTAssertEqual(json.parseValue(by: "missing"), "null")
        XCTAssertNil(DocumentPath.resolveIfPresent("missing", in: json))
        XCTAssertNil(RuleExpression("rows.*[id=\"A].*one.id"))
    }

    func testDirectHTMLParserUsesLastMatchAndExtractsTextOnce() throws {
        let doc = try SwiftSoup.parse("<p>v1.0.0</p><p>Release v2.4.1</p><b>42 kg</b><i>1.0.0 and 1.0.1</i>")
        XCTAssertEqual(doc.parseValue(by: "p"), "Release v2.4.1")
        XCTAssertEqual(doc.parseValue(by: "p | version"), "2.4.1")
        XCTAssertEqual(doc.parseValue(by: "b | leadingNumber"), "42")
        XCTAssertNil(doc.parseValue(by: "i | version"))
        XCTAssertNil(doc.parseValue(by: "p | leadingNumber"))
        XCTAssertNil(doc.parseValue(by: "p | version | version"))
    }

    func testStrictPathsOnProjectedCSVAndXML() throws {
        let csv = "name,Price (USD)\na,10\nb,30"
        let xml = #"<catalog><book id="b1">Hello</book><book id="b2">World</book></catalog>"#
        for (kind, body, path, expected) in [
            (TypeMetric.csv, csv, #"rows.*[name=b].*one."Price (USD)""#, "30"),
            (.xml, xml, "root.catalog.book.*[@attributes.id=b2].*one.#text", "World")
        ] {
            let doc = try MetricResponseDocument(data: Data(body.utf8), type: kind)
            let result = try doc.evaluate(rules: .init(parseRules: path), formatter: .default, pipeline: nil)
            guard case .value(let value) = result else { return XCTFail(path) }
            XCTAssertEqual(value, expected)
        }
    }

    func testTableDialectsAndLegacyRecipe() throws {
        let data = Data("\u{FEFF}feed;daily\r\n\r\nid;note;value\r\nx;\"a;\"\"b\"\"\r\nc\";17\r\ny;d;18".utf8)
        let rows = try XCTUnwrap(FeedFormats.jsonObject(from: data, kind: .csv)["rows"] as? [[String: String]])
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.first?["note"], "a;\"b\"\r\nc")
        XCTAssertEqual(rows.last?["value"], "18")
        let tsv = Data("id\tvalue\na\t10".utf8)
        XCTAssertEqual(FeedFormats.detect(data: tsv), .csv)
        let legacy = try MetricResponseDocument(data: tsv, type: .csv, schemaVersion: 1)
        XCTAssertThrowsError(try legacy.evaluate(rules: .init(parseRules: "rows.0.value"), formatter: .default, pipeline: nil, validatePath: true))
        let modern = try MetricResponseDocument(data: tsv, type: .csv, schemaVersion: 2)
        guard case .value("10") = try modern.evaluate(rules: .init(parseRules: "rows.0.value"), formatter: .default, pipeline: nil)
        else { return XCTFail("Missing tab-separated cell") }
    }

    func testRecordFollowsIdentityAndRequiresUniqueMatch() throws {
        let rules = ParseRules(parseRules: "rows.*[detail.name=A].*one.n | leadingNumber")
        func read(_ names: [String], version: Int = 2) throws -> String {
            let rows = names.enumerated().map { ["detail": ["name": $1], "n": "\($0 + 10) items"] as [String: Any] }
            let data = try JSONSerialization.data(withJSONObject: ["rows": rows])
            let doc = try MetricResponseDocument(data: data, type: .json, schemaVersion: version)
            guard case .value(let value) = try doc.evaluate(rules: rules, formatter: .default, pipeline: nil)
            else { return "" }
            return value
        }
        XCTAssertEqual(try read(["A", "B"]), "10")
        XCTAssertEqual(try read(["B", "A"]), "11")
        XCTAssertThrowsError(try read(["B"]))
        XCTAssertThrowsError(try read(["A", "A"]))
        XCTAssertThrowsError(try read(["A"], version: 1))
    }

    func testEscapedKeysAndValuesSurviveRuleRoundTrip() throws {
        let path = #"rows.*["x.y"."a""b"="X.2]=""ok"""].*one.result | version"#
        let rules = ParseRules(parseRules: path)
        let body = Data(#"{"rows":[{"x.y":{"a\"b":"X.2]=\"ok\""},"result":"v1.2.3"}]}"#.utf8)
        let doc = try MetricResponseDocument(data: body, type: .json)
        guard case .value("1.2.3") = try doc.evaluate(rules: rules, formatter: .default, pipeline: nil)
        else { return XCTFail("Quoted keys and values must match the intended row") }
        let encoded = try JSONEncoder().encode(rules)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["parseRules"])
        XCTAssertEqual(try JSONDecoder().decode(ParseRules.self, from: encoded).parseRules, rules.parseRules)
    }

    func testRecordUsesLocalCalendarOnEachRefresh() throws {
        let rules = ParseRules(parseRules: "rows.*[day=@today(America/New_York)].*one.v")
        let doc = try MetricResponseDocument(data: Data("day,v\n1969-12-31,7\n1970-01-01,9".utf8), type: .csv)
        for (seconds, expected) in [(0, "7"), (21600, "9")] {
            guard case .value(let value) = try doc.evaluate(rules: rules, formatter: .default, pipeline: nil, now: Date(timeIntervalSince1970: Double(seconds)))
            else { return XCTFail("Missing local date") }
            XCTAssertEqual(value, expected)
        }
    }

    func testRowLabelAndVersionMustBeUnambiguous() throws {
        func read(_ labels: [String], _ text: String = "Release v1.2.3") throws -> String {
            let rows = labels.map { "<tr><td>\($0)</td><td>\(text)</td></tr>" }.joined()
            let doc = try MetricResponseDocument(data: Data("<table>\(rows)</table>".utf8), type: .web)
            let rules = ParseRules(parseRules: "table tr:has(td:nth-child(1):contains(Lima)) > td:nth-child(2) | version")
            guard case .value(let value) = try doc.evaluate(rules: rules, formatter: .default, pipeline: nil)
            else { return "" }
            return value
        }
        XCTAssertEqual(try read(["Cusco", "Lima"]), "1.2.3")
        XCTAssertThrowsError(try read(["Lima", "Lima"]))
        XCTAssertThrowsError(try read(["Lima Norte"]))
        XCTAssertThrowsError(try read(["Lima"], "v1.2.3 and v2.3.4"))
    }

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
            var input = item
            input["type"] = item["ruleType"] ?? "none"
            input["value"] = item["ruleValue"]
            let rules = try JSONDecoder().decode(ParseRules.self, from: JSONSerialization.data(withJSONObject: input))
            let parser = MetricResponseParser(
                type: type, formatter: formatter, rules: rules, schemaVersion: item["schemaVersion"] as? Int ?? 1
            )
            let actual: String
            switch try? parser.parse(Data((item["body"] as! String).utf8)) {
            case .value(let value): actual = "V:\(value)"
            case .status(let status): actual = "S:\(status)"
            case .image: actual = "unexpected image"
            case nil: actual = "F:"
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
