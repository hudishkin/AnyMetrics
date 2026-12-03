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

    func testExportFileCanBeImported() throws {
        var metric = Mocks.metricJson
        metric.author = "tester"
        let fileURL = try MetricItemImportData.writeFile(for: metric, options: .default)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let data = try Data(contentsOf: fileURL)
        let imported = try JsonMetricParser().parse(data: data)

        XCTAssertEqual(imported.payload?.title, metric.title)
        XCTAssertEqual(imported.includes?.request, true)
        XCTAssertEqual(imported.includes?.widgetStyle, true)
        XCTAssertTrue(fileURL.lastPathComponent.hasSuffix(".json"))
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
