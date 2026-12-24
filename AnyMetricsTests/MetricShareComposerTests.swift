import XCTest
import AnyMetricsShared
@testable import AnyMetrics

final class MetricShareComposerTests: XCTestCase {

    func testFileNameKeepsAlphanumericsAndId() {
        let id = UUID(uuidString: "AABBCCDD-0000-0000-0000-000000000001")!
        let name = MetricShareComposer.fileName(title: "Bitcoin Price!", id: id)

        XCTAssertEqual(name, "share_bitcoin_price_aabbccdd.png")
    }

    func testFileNameFallbackWhenTitleIsSymbols() {
        let id = UUID(uuidString: "AABBCCDD-0000-0000-0000-000000000001")!
        let name = MetricShareComposer.fileName(title: "***", id: id)

        XCTAssertEqual(name, "share_metric_aabbccdd.png")
    }

    func testCaptionIncludesMetricTitle() {
        let caption = MetricShareComposer.caption(title: "Bitcoin")

        XCTAssertTrue(caption.contains("Bitcoin"))
        XCTAssertFalse(caption.isEmpty)
    }

    func testQRCodeImageIsGenerated() {
        let image = MetricShareComposer.qrImage(url: MetricShareComposer.appStoreURL, size: 120)

        XCTAssertNotNil(image)
        XCTAssertEqual(image?.size.width ?? 0, 120, accuracy: 2)
        XCTAssertEqual(image?.size.height ?? 0, 120, accuracy: 2)
    }

    func testQRCodeRejectsEmptySize() {
        XCTAssertNil(MetricShareComposer.qrImage(from: "https://example.com", size: 0))
    }

    func testAppStoreURLIsHTTPS() {
        XCTAssertEqual(MetricShareComposer.appStoreURL.scheme, "https")
        XCTAssertTrue(MetricShareComposer.appStoreURL.absoluteString.contains("1609900961"))
    }

    func testExportVersionDependsOnIncludedRulesAndPreservesThemOnImport() throws {
        var metric = Mocks.metricJson
        metric.request = RequestData(headers: ["X-Test": "fixture"], method: "GET", url: URL(string: "https://example.test/data")!)
        metric.schemaVersion = 2
        let requestOnly = MetricExportOptions(includeRequest: true, includeWidgetStyle: false, includeHeaders: false)
        let styleOnly = MetricExportOptions(includeRequest: false, includeWidgetStyle: true)
        for (path, expected) in [
            ("rows.0.note", "0.2"),
            ("rows.*[code=X].*one.note", "0.3"),
            ("rows.0.note | leadingNumber", "0.3"),
            ("rows.*[code=X].*one.note | version", "0.3")
        ] {
            let rules = ParseRules(parseRules: path)
            metric.rules = rules
            for options in [.default, requestOnly, styleOnly] {
                let exported = try MetricItemImportData.exportData(for: metric, options: options)
                let data = try JSONEncoder().encode(exported)
                let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
                let payload = try XCTUnwrap(root["payload"] as? [String: Any])
                let wireRules = payload["rules"] as? [String: Any]
                XCTAssertEqual(wireRules?.count, options.includeRequest ? 1 : nil)
                XCTAssertNil(payload["result"])
                XCTAssertNil(payload["resultWithError"])
                XCTAssertNil(payload["refreshFailed"])
                XCTAssertEqual(wireRules?["parseRules"] as? String, options.includeRequest ? path : nil)
                let decoded = try JsonMetricParser().parse(data: data)
                XCTAssertEqual(decoded.version, options.includeRequest ? expected : "0.2")
                XCTAssertEqual(decoded.payload?.rules, options.includeRequest ? rules : nil)
                if !options.includeHeaders { XCTAssertEqual(decoded.payload?.request?.headers, [:]) }
            }
        }
    }

    func testStoredMetricOmitsDefaultsAndPreservesComparisonsAndRefreshState() throws {
        var metric = Mocks.metricJson
        metric.result = "last value"
        metric.refreshFailed = true
        metric.resultWithError = true
        metric.formatter = .default
        for rules in [
            ParseRules(parseRules: "name", type: .equal, value: ""),
            ParseRules(parseRules: "name", type: .contains, value: "EUR", caseSensitive: true)
        ] {
            metric.rules = rules
            let data = try JSONEncoder().encode(metric)
            let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let formatter = try XCTUnwrap(payload["formatter"] as? [String: Any])
            XCTAssertEqual(Set(formatter.keys), ["format"])
            let restored = try JSONDecoder().decode(Metric.self, from: data)
            XCTAssertEqual(restored.rules, rules)
            XCTAssertEqual(restored.result, "last value")
            XCTAssertTrue(restored.refreshFailed)
            XCTAssertTrue(restored.resultWithError)
        }
    }

    func testSupportedFileVersionsAndUnversionedStorageAreIndependent() throws {
        let payload = #"{"title":"Imported","measure":"","type":"json","schemaVersion":2}"#
        for version in ["0.1", "0.2", "0.3", "0.4"] {
            let data = Data(#"{"version":"\#(version)","payload":\#(payload)}"#.utf8)
            if version == "0.4" {
                XCTAssertThrowsError(try JsonMetricParser().parse(data: data))
            } else {
                let decoded = try JsonMetricParser().parse(data: data)
                XCTAssertEqual(decoded.payload?.schemaVersion, 2)
                XCTAssertEqual(decoded.version, version)
            }
        }
    }

    func testExportFileCanBeImported() throws {
        var metric = Mocks.metricJson
        metric.author = "tester"
        metric.request = RequestData(headers: ["X-Test": "fixture"], method: "GET", url: URL(string: "https://example.com")!)
        metric.updated = Date()
        let fileURL = try MetricItemImportData.writeFile(for: metric, options: .default)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let data = try Data(contentsOf: fileURL)
        let imported = try JsonMetricParser().parse(data: data)

        XCTAssertEqual(imported.payload?.title, metric.title)
        XCTAssertEqual(imported.payload?.request, metric.request)
        XCTAssertNil(imported.payload?.updated)
        XCTAssertEqual(imported.includes?.request, true)
        XCTAssertEqual(imported.includes?.widgetStyle, true)
        XCTAssertTrue(fileURL.lastPathComponent.hasSuffix(".json"))
    }

    func testStyleOnlyExportContainsNoSourceMetadata() throws {
        var metric = Mocks.metricJson
        metric.title = "PrivateTitle"
        metric.measure = "privateUnits"
        metric.rules = ParseRules(parseRules: "privatePath", type: .equal, value: "privateToken")
        metric.author = "privateAuthor"
        metric.description = "privateDescription"
        metric.website = URL(string: "https://private.example")
        metric.updated = Date()
        let file = try MetricItemImportData.writeFile(
            for: metric, options: MetricExportOptions(includeRequest: false, includeWidgetStyle: true)
        )
        defer { try? FileManager.default.removeItem(at: file) }
        let data = try Data(contentsOf: file)
        let exported = try JsonMetricParser().parse(data: data)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let payload = try XCTUnwrap(json["payload"] as? [String: Any])
        XCTAssertTrue(Set(payload.keys).isSubset(of: ["title", "measure", "type", "widgetDesign", "widgetAppearance"]))
        XCTAssertNil(exported.author)
        XCTAssertNil(exported.payload?.rules)
        XCTAssertNil(exported.payload?.updated)
        XCTAssertNotEqual(exported.payload?.id, metric.id)
        XCTAssertEqual(exported.payload?.widgetAppearance, metric.resolvedAppearance)
        XCTAssertEqual(try WidgetStyleImport.parse(data: data), metric.resolvedAppearance)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).lowercased().contains("private"))
        XCTAssertFalse(file.lastPathComponent.contains("private"))
    }

    func testExportRejectsEmptySelectionAndReportsActualContents() throws {
        var metric = Mocks.metricJson
        metric.request = nil
        for request in [true, false] {
            XCTAssertThrowsError(try MetricItemImportData.exportData(
                for: metric, options: MetricExportOptions(includeRequest: request, includeWidgetStyle: false)
            ))
        }
        let exported = try MetricItemImportData.exportData(for: metric)
        XCTAssertEqual(exported.includes, MetricExportIncludes(request: false, widgetStyle: true))
        XCTAssertNil(exported.payload?.request)
    }

    func testEncodedDatesMatchCurlWithoutDecodingOtherParameters() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/%7Btoday%7D?a=%7byesterday%7d&b=%7Bdate%3AyyyyMMdd%7D&c=a%2Fb%26x%3D%7Bother%7D"))
        let timezone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let clock = Date(timeIntervalSince1970: 86400)
        let expected = "https://example.com/1970-01-02?a=1970-01-01&b=19700102&c=a%2Fb%26x%3D%7Bother%7D"
        XCTAssertEqual(DynamicURL.resolve(url, timezone: timezone, clock: clock).absoluteString, expected)
        let request = RequestData(headers: [:], method: "GET", url: url)
        XCTAssertTrue(MetricShareComposer.curlCommand(
            for: request, includeHeaders: false, clock: clock, timezone: timezone
        ).contains(expected))
    }

    func testExportOmitsRequestWhenDisabled() throws {
        let metric = Metric(
            id: UUID(),
            title: "Bitcoin",
            measure: "USD",
            type: .json,
            request: RequestData(
                headers: ["Authorization": "secret"],
                method: "GET",
                url: URL(string: "https://example.com/price")!
            )
        )
        let fileURL = try MetricItemImportData.writeFile(
            for: metric,
            options: MetricExportOptions(includeRequest: false, includeWidgetStyle: true)
        )
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let data = try Data(contentsOf: fileURL)
        let imported = try JsonMetricParser().parse(data: data)
        let json = String(decoding: data, as: UTF8.self)

        XCTAssertNil(imported.payload?.request)
        XCTAssertEqual(imported.includes?.request, false)
        XCTAssertEqual(imported.includes?.widgetStyle, true)
        XCTAssertFalse(json.contains("secret"))
    }

    func testSharePayloadDoesNotExposeRawAppStoreURL() {
        let imageURL = FileManager.default.temporaryDirectory.appendingPathComponent("share.png")
        let json = FileManager.default.temporaryDirectory.appendingPathComponent("metric.json")
        let payload = MetricSharePayload(
            image: UIImage(),
            imageURL: imageURL,
            metricURL: json,
            caption: "Hello",
            kind: .file,
            includesRequest: true
        )

        XCTAssertEqual(payload.fileURLs, [imageURL, json])
        XCTAssertEqual(payload.activityItems.count, 3)
        XCTAssertFalse(payload.activityItems.contains { item in
            (item as? URL) == MetricShareComposer.appStoreURL
        })
        XCTAssertTrue(payload.activityItems.contains { $0 is MetricShareFileItem })
        XCTAssertTrue(payload.activityItems.contains { $0 is MetricShareImageItem })
    }

    func testExportOmitsHeadersWhenDisabled() throws {
        let metric = Metric(
            id: UUID(),
            title: "Bitcoin",
            measure: "USD",
            type: .json,
            request: RequestData(
                headers: ["Authorization": "secret"],
                method: "GET",
                url: URL(string: "https://example.com/price")!,
                requestBody: "{\"q\":1}"
            )
        )
        let fileURL = try MetricItemImportData.writeFile(
            for: metric,
            options: MetricExportOptions(includeRequest: true, includeWidgetStyle: true, includeHeaders: false)
        )
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let data = try Data(contentsOf: fileURL)
        let imported = try JsonMetricParser().parse(data: data)
        let json = String(decoding: data, as: UTF8.self)

        XCTAssertEqual(imported.payload?.request?.url.absoluteString, "https://example.com/price")
        XCTAssertEqual(imported.payload?.request?.headers, [:])
        XCTAssertEqual(imported.payload?.request?.requestBody, "{\"q\":1}")
        XCTAssertFalse(json.contains("secret"))
    }

    func testCurlIncludesMethodHeadersBodyAndResolvedURL() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let clock = calendar.date(from: DateComponents(year: 2026, month: 3, day: 4))!
        let request = RequestData(
            headers: ["Z-Token": "it's", "Accept": "application/json"],
            method: "post",
            url: URL(string: "https://example.com/{today}")!,
            requestBody: "{\"a\":1}"
        )

        let command = MetricShareComposer.curlCommand(
            for: request,
            includeHeaders: true,
            clock: clock,
            timezone: TimeZone(secondsFromGMT: 0)!
        )

        XCTAssertEqual(
            command,
            """
            curl -X 'POST' \\
              -H 'Accept: application/json' \\
              -H 'Z-Token: it'\\''s' \\
              --data-raw '{"a":1}' \\
              'https://example.com/2026-03-04'
            """
        )
    }

    func testCurlOmitsHeadersWhenDisabled() {
        let request = RequestData(
            headers: ["Authorization": "secret"],
            method: "GET",
            url: URL(string: "https://example.com/price")!
        )

        let command = MetricShareComposer.curlCommand(for: request, includeHeaders: false)

        XCTAssertFalse(command.contains("secret"))
        XCTAssertFalse(command.contains("-H"))
        XCTAssertTrue(command.contains("curl -X 'GET'"))
        XCTAssertTrue(command.contains("'https://example.com/price'"))
    }

    func testCurlShareIsPlainText() {
        let command = "curl -X 'GET' \\\n  'https://example.com'"
        let payload = MetricSharePayload(
            image: UIImage(),
            imageURL: nil,
            metricURL: nil,
            caption: command,
            kind: .curl,
            includesRequest: true,
            includesHeaders: false,
            text: command
        )

        XCTAssertFalse(payload.includesFile)
        XCTAssertTrue(payload.fileURLs.isEmpty)
        XCTAssertEqual(payload.activityItems.count, 1)
        XCTAssertEqual((payload.activityItems[0] as? MetricSharePlainTextItem)?.text, command)
    }

    func testImageOnlyShareOmitsFileAndCaption() {
        let imageURL = FileManager.default.temporaryDirectory.appendingPathComponent("share.png")
        let payload = MetricSharePayload(
            image: UIImage(),
            imageURL: imageURL,
            metricURL: nil,
            caption: "Hello",
            kind: .image,
            includesRequest: false
        )

        XCTAssertFalse(payload.includesFile)
        XCTAssertFalse(payload.includesRequest)
        XCTAssertEqual(payload.fileURLs, [imageURL])
        XCTAssertEqual(payload.activityItems.count, 1)
        XCTAssertTrue(payload.activityItems.first is MetricShareImageItem)
        XCTAssertFalse(payload.activityItems.contains { $0 is MetricShareFileItem })
        XCTAssertFalse(payload.activityItems.contains { $0 is MetricShareTextItem })
    }

    func testMessengerShareOmitsLinkFromCaption() {
        let telegram = MetricShareTextItem.text(
            caption: "Hello",
            activityType: UIActivity.ActivityType("ph.telegra.Telegraph.Share")
        )
        let mail = MetricShareTextItem.text(caption: "Hello", activityType: .mail)

        XCTAssertEqual(telegram, "Hello")
        XCTAssertTrue(mail.contains(MetricShareComposer.appStoreURL.absoluteString))
    }

    func testTelegramIsTreatedAsFileFirstMessenger() {
        XCTAssertTrue(MetricShareActivity.prefersFilesOverLinks(UIActivity.ActivityType("ph.telegra.Telegraph.Share")))
        XCTAssertFalse(MetricShareActivity.prefersFilesOverLinks(.mail))
    }
}
