import XCTest
import UIKit
import VVSI
@testable import AnyMetrics
@testable import AnyMetricsShared

final class MetricFormTests: XCTestCase {
    private let url = URL(string: "https://example.test/temperature")!


    func testParserRulesSurviveApiStorageAndEditing() throws {
        let wire = Data(#"{"type":"none","caseSensitive":false,"parseRules":"rows.*[name=A].*one.note | version"}"#.utf8)
        let remote = try JSONDecoder().decode(BuilderAPI.Rules.self, from: wire)
        var metric = sample()
        metric.schemaVersion = 2
        metric.rules = try JSONDecoder().decode(ParseRules.self, from: wire)
        let decoded = try JSONDecoder().decode(Metric.self, from: JSONEncoder().encode(metric))
        let request = RequestFormView.Interactor(metric: decoded)
        var form = MetricFormView.Interactor(metric: decoded, requestInteractor: request).initialState
        form.title = "Renamed"
        var inputState = request.initialState
        inputState.completedAt = Date()
        inputState.requestStatus = .success
        form.evaluatedAt = inputState.completedAt
        let data = Data(#"{"rows":[{"name":"B","note":"v1.2.3"},{"name":"A","note":"v4.5.6"}]}"#.utf8)
        form.evaluate(try MetricResponseDocument(data: data, type: .json, schemaVersion: inputState.schemaVersion))
        XCTAssertEqual(form.result, "4.5.6")
        let saved = try XCTUnwrap(Metric(formState: form, requestState: inputState))
        let input = GeneratedMetricAdapter.metricInput(from: saved, includeHeaders: false)
        XCTAssertEqual(input.schemaVersion, 2)
        let expression = "rows.*[name=A].*one.note | version"
        XCTAssertEqual(input.rules?.parseRules, expression)
        XCTAssertEqual(remote.parseRules, expression)
        XCTAssertEqual(form.parseRules, expression)
        let outbound = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(input.rules)) as? [String: Any])
        XCTAssertEqual(Set(outbound.keys), ["parseRules"])
        XCTAssertEqual(try MetricItemImportData.exportData(for: saved).version, "0.3")
        form.parseRules = "rows.0.name"
        XCTAssertFalse(form.rules.requiresExtendedParser)
        form.evaluate(try MetricResponseDocument(data: data, type: .json, schemaVersion: inputState.schemaVersion))
        let simple = try XCTUnwrap(Metric(formState: form, requestState: inputState))
        XCTAssertEqual(try MetricItemImportData.exportData(for: simple).version, "0.2")
        XCTAssertTrue(RuntimeCapabilities.current.csvFeatures?.contains("preamble") == true)
        XCTAssertEqual(RuntimeCapabilities.current.parserFeatures, ["inlineRules"])
    }

    func testReleaseComparisonAndInlineRuleSurviveEditingAnotherMetric() throws {
        let first = UUID()
        let second = UUID()
        let raw = #"""
        ["\#(first.uuidString)",{"id":"\#(first.uuidString)","type":"json","title":"Status","measure":"",
        "rules":{"type":"equal","parseRules":"rows.0.code","value":"A","caseSensitive":true},"result":"A"},
        "\#(second.uuidString)",{"id":"\#(second.uuidString)","type":"json","title":"Count","measure":"","schemaVersion":2,
        "rules":{"parseRules":"rows.*[code=A].*one.v | leadingNumber"},"result":"17"}]
        """#
        var library = try XCTUnwrap(Metrics(rawValue: raw))
        library[second]?.title = "Renamed"
        let restored = try XCTUnwrap(Metrics(rawValue: library.rawValue))
        let status = try XCTUnwrap(restored[first])
        let count = try XCTUnwrap(restored[second])
        XCTAssertEqual(restored.count, 2)
        XCTAssertEqual(status.rules, ParseRules(parseRules: "rows.0.code", type: .equal, value: "A", caseSensitive: true))
        XCTAssertEqual(status.result, "A")
        XCTAssertEqual(count.title, "Renamed")
        XCTAssertEqual(count.result, "17")
        let data = Data(#"{"rows":[{"code":"a","v":"99 kg"},{"code":"A","v":"31 kg"}]}"#.utf8)
        guard case .status(false) = try MetricResponseParser(metric: status).parse(data),
              case .value("31") = try MetricResponseParser(metric: count).parse(data)
        else { return XCTFail("The saved rules no longer select the intended values") }
    }

    func testSavedInlineRulePreservesValuesAndHistoryWithoutRewritingOnRead() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let id = UUID()
        let old = #"""
        ["\#(id.uuidString)",{"id":"\#(id.uuidString)","type":"json","title":"Amount","measure":"kg",
        "request":{"method":"GET","headers":{},"url":"https://example.test/data"},"schemaVersion":2,
        "rules":{"parseRules":"rows.*[code=A].*one.v | leadingNumber"},
        "result":"29","updated":12345}]
        """#
        defaults.set(old, forKey: "library")
        let store = MetricStore(defaults: defaults, key: "library")
        let metric = try XCTUnwrap(store.metrics[id])
        XCTAssertEqual(metric.rules?.parseRules, "rows.*[code=A].*one.v | leadingNumber")
        XCTAssertEqual(metric.result, "29")
        XCTAssertEqual(defaults.string(forKey: "library"), old)
        let data = Data(#"{"rows":[{"code":"B","v":"9 kg"},{"code":"A","v":"31 kg"}]}"#.utf8)
        guard case .value("31") = try MetricResponseParser(metric: metric).parse(data)
        else { return XCTFail("The old sample index was reused") }
        store.addMetric(metric: metric, recordHistory: false)
        let saved = try XCTUnwrap(MetricStore(defaults: defaults, key: "library").metrics[id])
        XCTAssertFalse(MetricHistoryStore.shouldReset(existing: metric, incoming: saved))
        XCTAssertEqual(saved.updated, metric.updated)
        XCTAssertEqual(saved.rules, metric.rules)
        XCTAssertEqual(saved.result, "29")
    }

    @MainActor
    func testOldJSONMetricKeepsCommaFallbackAfterEditAndExchange() async throws {
        let original = Data(#"{"title":"Table","type":"json","measure":"","schemaVersion":2,"request":{"url":"https://example.test/data.csv","method":"GET","headers":{}},"rules":{"type":"none","parseRules":"rows.0.value","caseSensitive":false}}"#.utf8)
        let metric = try JSONDecoder().decode(Metric.self, from: original)
        let request = RequestFormView.Interactor(metric: metric, session: session())
        XCTAssertTrue(request.initialState.legacyCSV)
        let preview = ViewState(request)
        preview.trigger(.makeRequest)
        try await waitUntil { preview.state.requestStatus == .success }
        var form = MetricFormView.Interactor(metric: metric, requestInteractor: request).initialState
        form.title = "Renamed"
        form.evaluatedAt = preview.state.completedAt
        form.evaluate(request.document)
        XCTAssertEqual(form.result, "43")
        let saved = try XCTUnwrap(Metric(formState: form, requestState: preview.state))
        let file = try MetricItemImportData.exportData(for: saved)
        XCTAssertEqual(file.version, "0.2")
        let imported = try XCTUnwrap(JsonMetricParser().parse(data: JSONEncoder().encode(file)).payload)
        XCTAssertFalse(MetricHistoryStore.shouldReset(existing: metric, incoming: imported))
        let data = Data("value,labels;tags;group\n43,X;Y;Z\n34,P;Q;R".utf8)
        for candidate in [metric, saved, imported, imported.duplicated()] {
            guard case .value("43") = try MetricResponseParser(metric: candidate).parse(data, url: candidate.request?.url) else {
                return XCTFail("The original comma-delimited column was lost")
            }
        }
    }

    func testPreviewDeterminesFileVersionForManualAndAutoDetectedTables() throws {
        for (body, extended) in [
            ("code,value\na,\"1,2\"\nb,3", false),
            ("code;value\na;1\nb;3", true),
            ("code\tvalue\na\t1\nb\t3", true),
            ("metadata\n\ncode,value\na,1\nb,3", true),
            ("code,value\n\"a\r\nx\",1\nb,3", true)
        ] {
            for type in [TypeMetric.csv, .json] {
                let data = Data(body.utf8)
                let url = URL(string: "https://example.test/report.csv")!
                let document = try MetricResponseDocument(data: data, type: type, url: url)
                XCTAssertEqual(document.requiresExtendedCSV, extended)
                var input = RequestFormView.VState()
                input.apply(.setTypeMetric(type))
                input.requiresExtendedCSV = document.requiresExtendedCSV
                let metric = Metric(
                    id: UUID(), title: "Table", measure: "", type: type,
                    request: .init(headers: [:], method: "GET", url: url),
                    rules: .init(parseRules: "rows.1.value"), schemaVersion: 2, legacyCSV: input.legacyCSVForSave
                )
                let file = try MetricItemImportData.exportData(for: metric)
                XCTAssertEqual(file.version, extended ? "0.3" : "0.2")
                let saved = try XCTUnwrap(JsonMetricParser().parse(data: JSONEncoder().encode(file)).payload)
                guard case .value("3") = try MetricResponseParser(metric: saved).parse(data, url: url) else {
                    return XCTFail("Table parser changed during import")
                }
                input.apply(.setRequestUrl("https://example.test/other"))
                XCTAssertNil(input.legacyCSVForSave)
            }
        }
    }

    func testNewManualTableUsesCurrentSchemaAndOldMetricsKeepTheirs() throws {
        let form = MetricFormView.VState(id: UUID(), isNew: true)
        let request = RequestFormView.VState()
        XCTAssertEqual(form.schemaVersion, 2)
        XCTAssertEqual(request.schemaVersion, form.schemaVersion)
        let old = sample()
        let edit = RequestFormView.Interactor(metric: old)
        XCTAssertEqual(edit.initialState.schemaVersion, 1)
        XCTAssertEqual(MetricFormView.Interactor(metric: old, requestInteractor: edit).initialState.schemaVersion, 1)
        var changed = old
        changed.schemaVersion = 2
        XCTAssertTrue(MetricHistoryStore.shouldReset(existing: old, incoming: changed))
    }

    func testPreExtensionLibrarySurvivesEditingRefreshAndNewRecipes() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let history = MetricHistoryStore(retentionDays: 7, directoryURL: directory)
        let store = MetricStore(defaults: defaults, key: "library", history: history)
        // The released app stored UUID-keyed dictionaries as alternating keys and values.
        let first = UUID()
        let second = UUID()
        let saved = """
        ["\(first)", {
          "id":"\(first)","title":"Weather","measure":"°C","type":"json","result":"17",
          "request":{"method":"POST","url":"https://example.test/data","headers":{"X-Unit":"C"},"requestBody":"{}"},
          "formatter":{"format":"none","fraction":3},"interval":86400,"rules":{"parseRules":"temp"},
          "created":1000,"updated":\(Date().timeIntervalSinceReferenceDate - 60)
        }, "\(second)", {
          "id":"\(second)","title":"Reading","measure":"","type":"csv","schemaVersion":2,"result":"42",
          "request":{"method":"GET","url":"https://example.test/table","headers":{}},
          "rules":{"type":"none","parseRules":"rows.0.value","caseSensitive":false},"created":2000
        }]
        """
        defaults.set(saved, forKey: "library")
        let old = try XCTUnwrap(store.metrics[first])
        let table = try XCTUnwrap(store.metrics[second])
        XCTAssertEqual(defaults.string(forKey: "library"), saved)
        XCTAssertEqual(old.schemaVersion, 1)
        XCTAssertEqual(table.schemaVersion, 2)
        XCTAssertFalse(table.requiresExtendedParser)
        XCTAssertFalse(old.requiresExtendedParser)
        store.seedHistoryFromLibrary()
        let request = RequestFormView.Interactor(metric: old)
        var form = MetricFormView.Interactor(metric: old, requestInteractor: request).initialState
        form.title = "Renamed"
        var edited = try XCTUnwrap(Metric(formState: form, requestState: request.initialState))
        XCTAssertFalse(MetricHistoryStore.shouldReset(existing: old, incoming: edited))
        store.addMetric(metric: edited)
        edited.apply(parseResult: .value("19"))
        store.saveRefresh(edited)
        var modern = sample()
        modern.schemaVersion = 2
        modern.rules = .init(parseRules: "release | version")
        store.addMetric(metric: modern, recordHistory: false)

        let reloaded = MetricStore(defaults: defaults, key: "library", history: history).metrics
        XCTAssertEqual(Set(reloaded.keys), [first, second, modern.id])
        let refreshed = try XCTUnwrap(reloaded[first])
        XCTAssertEqual(refreshed.title, "Renamed")
        XCTAssertEqual(refreshed.result, "19")
        XCTAssertEqual(refreshed.schemaVersion, 1)
        XCTAssertEqual(refreshed.request, old.request)
        XCTAssertEqual(refreshed.interval, old.interval)
        XCTAssertEqual(refreshed.created, old.created)
        XCTAssertEqual(refreshed.formatter, old.formatter)
        let samples = history.days(for: first).flatMap(\.samples).sorted { $0.at < $1.at }
        XCTAssertEqual(samples.map(\.value), ["17", "19"])
        XCTAssertEqual(reloaded[modern.id]?.rules?.parseRules, "release | version")
        let csv = try XCTUnwrap(reloaded[second])
        XCTAssertFalse(MetricHistoryStore.shouldReset(existing: table, incoming: csv))
        XCTAssertTrue(csv.legacyCSV)
        XCTAssertTrue(csv.duplicated().legacyCSV)
        XCTAssertTrue(RequestFormView.VState(metric: csv).legacyCSV)
        // More semicolons than commas must not change the column the old app read.
        let data = Data("value,labels;tags;group\n43,X;Y;Z\n34,P;Q;R".utf8)
        guard case .value("43") = try MetricResponseParser(metric: csv).parse(data) else {
            return XCTFail("Stored CSV no longer refreshes")
        }
        let fresh = Metric(
            id: UUID(), title: "New table", measure: "", type: .csv,
            request: csv.request, rules: .init(parseRules: "rows.0.tags"), schemaVersion: 2
        )
        store.addMetric(metric: fresh, recordHistory: false)
        let current = try XCTUnwrap(store.metrics[fresh.id])
        XCTAssertFalse(current.legacyCSV)
        guard case .value("Y") = try MetricResponseParser(metric: current).parse(data) else {
            return XCTFail("New table lost automatic separator detection")
        }
    }

    private func sample() -> Metric {
        Metric(
            id: UUID(), title: "Weather", measure: "°C", type: .json, valueKind: .numeric,
            result: "17", request: .init(headers: [:], method: "POST", url: url, timeout: 5, requestBody: "{}"),
            formatter: .init(length: 0, fraction: 3), rules: .init(parseRules: "temp"),
            updated: Date(timeIntervalSince1970: 123456), interval: 86400
        )
    }

    private func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FormResponseStub.self]
        return URLSession(configuration: config)
    }

    func testThemeSavePreservesRequestHistoryAndStaleValue() throws {
        var metric = sample()
        metric.refreshFailed = true
        let request = RequestFormView.Interactor(metric: metric)
        var form = MetricFormView.Interactor(metric: metric, requestInteractor: request).initialState
        form.setAppearance(.preset(WidgetDesign.plain))
        form.title = "Station"
        let saved = try XCTUnwrap(Metric(formState: form, requestState: request.initialState))
        XCTAssertEqual(saved.title, "Station")
        XCTAssertEqual(saved.request, metric.request)
        XCTAssertEqual(saved.formatter, metric.formatter)
        XCTAssertEqual(saved.interval, metric.interval)
        XCTAssertEqual(saved.valueKind, metric.valueKind)
        XCTAssertEqual(saved.updated, metric.updated)
        XCTAssertTrue(saved.refreshFailed)
        XCTAssertFalse(MetricHistoryStore.shouldReset(existing: metric, incoming: saved))
    }

    @MainActor
    func testThemeSaveKeepsConcurrentRefreshAndDoesNotRecordAnotherSample() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let history = MetricHistoryStore(retentionDays: 7, directoryURL: directory)
        let dashboard = MetricStore(defaults: defaults, key: "dashboard", history: history)
        let personal = MetricStore(defaults: defaults, key: "personal", history: history)
        var metric = sample()
        metric.updated = Date()
        dashboard.addMetric(metric: metric)
        let state = ViewState(MainView.Interactor(di: DI(metricStore: dashboard, personalMetricStore: personal)))
        var updated = metric
        updated.apply(parseResult: .value("21"))
        dashboard.addMetric(metric: updated)
        let historyBefore = history.days(for: metric.id)
        metric.title = "Renamed"
        state.trigger(.saveMetricForm(metric, themeOnly: true))
        XCTAssertEqual(dashboard.metrics[metric.id]?.title, "Renamed")
        XCTAssertEqual(dashboard.metrics[metric.id]?.result, "21")
        XCTAssertEqual(personal.metrics[metric.id]?.result, "21")
        XCTAssertEqual(history.days(for: metric.id), historyBefore)
        XCTAssertTrue(dashboard.shouldUseFormSnapshot(id: metric.id))
        updated.apply(parseResult: .value("22"))
        XCTAssertEqual(dashboard.saveRefresh(updated).title, "Renamed")
        updated.request?.url = url.appendingPathComponent("obsolete")
        updated.apply(parseResult: .value("999"))
        XCTAssertEqual(dashboard.saveRefresh(updated).result, "22")
    }

    func testCustomIntervalAndTimeoutSurviveFullEdit() throws {
        let metric = sample()
        let input = RequestFormView.Interactor(metric: metric)
        var request = input.initialState
        var form = MetricFormView.Interactor(metric: metric, requestInteractor: input).initialState
        request.requestStatus = .success
        request.completedAt = Date()
        XCTAssertTrue(request.refreshInterval.choices.contains(.init(from: 86400)))
        XCTAssertFalse(form.canAdvance(request))
        form.evaluatedAt = request.completedAt
        form.evaluate(try MetricResponseDocument(data: Data(#"{"temp":21}"#.utf8), type: .json))
        let saved = try XCTUnwrap(Metric(formState: form, requestState: request))
        XCTAssertEqual(saved.result, "21")
        XCTAssertEqual(saved.updated, request.completedAt)
        XCTAssertEqual(saved.request, metric.request)
        XCTAssertEqual(saved.interval, 86400)
        XCTAssertEqual(saved.formatter, metric.formatter)
        XCTAssertFalse(MetricHistoryStore.shouldReset(existing: metric, incoming: saved))
    }

    func testStatusUsesHTTPVerdictAndTransportFailureHasNoSample() async throws {
        let session = session()
        let form = MetricFormView.VState(id: UUID(), isNew: true, title: "API")
        var request = RequestFormView.VState()
        request.typeMetric = .checkStatus
        request.httpMethodType = .HEAD
        for (route, expected) in [("empty", true), ("down", false)] {
            request.requestUrl = url.appendingPathComponent(route).absoluteString
            let response = try await RequestFormView.Interactor.load(request, session: session)
            request.httpStatusOK = response.httpStatusOK
            request.requestStatus = .success
            request.completedAt = Date()
            let saved = try XCTUnwrap(Metric(formState: form, requestState: request))
            XCTAssertEqual(saved.resultWithError, !expected)
            XCTAssertEqual(MetricHistoryStore.snapshot(of: saved)?.value, expected ? "good" : "bad")
        }
        request.clearResponse()
        request.requestStatus = .error
        let unverified = try XCTUnwrap(Metric(formState: form, requestState: request))
        XCTAssertNil(unverified.updated)
        XCTAssertTrue(unverified.refreshFailed)
        XCTAssertNil(MetricHistoryStore.snapshot(of: unverified))
        XCTAssertEqual(MetricDisplayHelpers.valueString(for: unverified, goodLabel: "OK", badLabel: "Bad"), "Error")
        request.resultKind = .image
        XCTAssertFalse(request.canMakeRequest)
    }

    func testSaveDefersWidgetRequestOnlyForSavedMetric() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = MetricStore(defaults: defaults)
        let now = Date()
        let id = UUID()
        store.deferWidgetFetchAfterFormSave(id: id, now: now)
        XCTAssertTrue(store.shouldUseFormSnapshot(id: id, now: now))
        XCTAssertFalse(store.shouldUseFormSnapshot(id: UUID(), now: now))
        XCTAssertFalse(store.shouldUseFormSnapshot(id: id, now: now.addingTimeInterval(301)))
    }

    @MainActor
    func testSecondResponseAndTimeoutReplacePreviousDocument() async throws {
        let metric = sample()
        let interactor = RequestFormView.Interactor(metric: metric, session: session())
        let request = ViewState(interactor)
        let form = ViewState(MetricFormView.Interactor(metric: metric, requestInteractor: interactor))
        for route in ["temperature", "again", "fail"] {
            let nextURL = url.appendingPathComponent(route).absoluteString
            request.trigger(.setRequestUrl(nextURL))
            try await waitUntil { request.state.requestUrl == nextURL }
            request.trigger(.makeRequest)
            try await waitUntil { [.success, .error].contains(request.state.requestStatus) }
            form.trigger(.syncResponse(request.state))
            try await waitUntil { form.state.evaluatedAt == request.state.completedAt }
            if route == "fail" {
                XCTAssertNil(interactor.document)
                XCTAssertTrue(request.state.response.isEmpty)
                XCTAssertTrue(form.state.result.isEmpty)
                XCTAssertFalse(request.state.canSetupResponse)
            } else {
                XCTAssertEqual(form.state.result, "21")
                XCTAssertTrue(form.state.canAdvance(request.state))
            }
        }
    }

    @MainActor
    func testChangingKindCancelsPendingResponse() async throws {
        var metric = sample()
        metric.request?.url = url.appendingPathComponent("slow")
        let interactor = RequestFormView.Interactor(metric: metric, session: session())
        let request = ViewState(interactor)
        request.trigger(.makeRequest)
        try await waitUntil { request.state.requestStatus == .loading }
        request.trigger(.setResultKind(.image))
        try await waitUntil { request.state.resultKind == .image }
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(request.state.requestStatus, .none)
        XCTAssertNil(interactor.document)
        XCTAssertNil(request.state.completedAt)
    }

    @MainActor
    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        throw URLError(.timedOut)
    }

    func testScalarAndEmptyResponses() async throws {
        let session = session()
        var input = RequestFormView.VState()
        input.requestUrl = url.appendingPathComponent("scalar").absoluteString
        let response = try await RequestFormView.Interactor.load(input, session: session)
        XCTAssertEqual(response.document?.isScalar, true)
        var form = MetricFormView.VState(id: UUID(), isNew: true)
        form.evaluate(response.document)
        XCTAssertEqual(form.result, "870000")
        for route in ["empty", "invalid"] {
            input.requestUrl = url.appendingPathComponent(route).absoluteString
            do {
                _ = try await RequestFormView.Interactor.load(input, session: session)
                XCTFail("Unexpected success for \(route)")
            } catch is RequestFormView.Interactor.UnsupportedResponse {}
        }
    }

    func testPipelineAndManualPathUseSameDocument() throws {
        let data = Data(#"{"items":[1,2,3],"temp":21}"#.utf8)
        let document = try MetricResponseDocument(data: data, type: .json)
        var form = MetricFormView.VState(id: UUID(), isNew: true, parseRules: "temp")
        form.pipeline = TransformPipeline(schemaVersion: 2, extract: .init(path: "items"), transforms: [.count])
        form.evaluate(document)
        XCTAssertEqual(form.result, "3")
        let runtime = MetricResponseParser(type: .json, formatter: form.formatter, rules: form.rules, pipeline: form.pipeline)
        guard case .value(let value) = try runtime.parse(data) else { return XCTFail("Missing runtime result") }
        XCTAssertEqual(value, form.result)
        form.pipeline = nil
        form.evaluate(document)
        XCTAssertEqual(form.result, "21")
    }

    func testMissingPathIsDifferentFromNullAndComparisonShowsFormattedOperand() throws {
        let document = try MetricResponseDocument(data: Data(#"{"temp":125.16,"empty":null}"#.utf8), type: .json)
        var form = MetricFormView.VState(id: UUID(), isNew: true, parseRules: "typo")
        form.evaluate(document)
        XCTAssertTrue(form.hasParseRuleError)
        form.parseRules = "empty"
        form.evaluate(document)
        XCTAssertFalse(form.hasParseRuleError)
        XCTAssertEqual(form.result, "null")
        form.parseRules = "temp"
        form.typeRule = .contains
        form.maxLengthValue = 2
        form.evaluate(document)
        XCTAssertEqual(form.comparisonOperand, "12")
        var request = RequestFormView.VState(metric: sample())
        request.requestStatus = .success
        request.completedAt = Date()
        form.evaluatedAt = request.completedAt
        XCTAssertFalse(form.canAdvance(request))
        form.parseConfigurationValue = "12"
        form.evaluate(document)
        XCTAssertTrue(form.canAdvance(request))
        XCTAssertFalse(form.resultWithError)
    }

    func testDuplicateHeaderRenamePreservesBothValues() {
        var request = RequestFormView.VState()
        request.httpHeaders = ["Accept": "text/plain", "X-Other": "other"]
        let original = request.httpHeaders
        request.apply(.editHeader(oldName: "X-Other", newName: "accept", newValue: "new"))
        request.apply(.addHeader(name: "ACCEPT", value: "new"))
        request.apply(.addHeader(name: "Invalid Name", value: "new"))
        request.apply(.addHeader(name: "X-Test", value: "value\nx: other"))
        XCTAssertEqual(request.httpHeaders, original)
        request.apply(.editHeader(oldName: "Accept", newName: "accept", newValue: "new"))
        XCTAssertEqual(request.httpHeaders["accept"], "new")
    }

    func testHTMLTargetsResolveTappedNodeAndSkipAttributes() throws {
        let html = """
        <p class="price" title="17">17</p><p class="price">21</p>
        <span id="east">16</span><span id="west">16</span><p>Rain &amp; snow</p>
        """
        let targets = ParseRulePathBuilder.tapTargets(in: html, type: .html)
        XCTAssertEqual(targets.count, 5)
        let document = try MetricResponseDocument(data: Data(html.utf8), type: .web)
        for (target, expected) in zip(targets, ["17", "21", "16", "16", "Rain & snow"]) {
            let result = try document.evaluate(rules: .init(parseRules: target.parseRule), formatter: .default, pipeline: nil)
            guard case .value(let text) = result else { return XCTFail("Missing value") }
            XCTAssertEqual(text, expected)
        }
        XCTAssertEqual(targets.first?.range.location, (html as NSString).range(of: ">17").location + 1)
        XCTAssertEqual(targets.map(\.parseRule).suffix(3).prefix(2), ["#east", "#west"])
    }

    func testHTMLRepeatedRowsHaveOneTargetPerValue() {
        let html = String(repeating: "<p class='count'>0</p>", count: 250)
        let targets = ParseRulePathBuilder.tapTargets(in: html, type: .html)
        XCTAssertEqual(targets.count, 250)
        XCTAssertEqual(Set(targets.map(\.range)).count, 250)
        XCTAssertEqual(Set(targets.map(\.parseRule)).count, 250)
    }

    func testLayoutSyncChoicePersistsAndPaletteKeepsCustomColor() throws {
        var appearance = WidgetAppearance.roundedCard
        appearance.medium.background.imageOffsetX = 0.1
        XCTAssertFalse(appearance.shouldSyncSizes)
        appearance.syncSizes = true
        let data = try JSONEncoder().encode(appearance)
        XCTAssertTrue(try JSONDecoder().decode(WidgetAppearance.self, from: data).shouldSyncSizes)
        appearance.small.updateElement(kind: .measure) { $0.color = .hex("#123456") }
        appearance.small.applyGradient(.haze)
        XCTAssertEqual(appearance.small.element(kind: .title)?.color, .hex("#1C1917"))
        appearance.small.applyGradient(.space)
        XCTAssertEqual(appearance.small.element(kind: .title)?.color, .hex("#FFFFFF"))
        XCTAssertEqual(appearance.small.element(kind: .measure)?.color, .hex("#123456"))
    }

    func testFontDefaultsFollowDisplayedValue() throws {
        let value = try XCTUnwrap(WidgetAppearance.roundedCard.small.element(kind: .value))
        var metric = sample()
        XCTAssertEqual(value.resolvedFontDesign(for: metric, palette: .widget()), .rounded)
        metric.result = "A longer piece of text"
        XCTAssertEqual(value.resolvedFontDesign(for: metric, palette: .widget()), .system)
    }

    func testImportedBackgroundsStayInMemoryAndFailTogether() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let session = session()
        var style = WidgetAppearance.roundedCard
        style.small.background.fill = .image(.url(url.appendingPathComponent("image").absoluteString))
        style.medium.background.fill = .image(.url(url.appendingPathComponent("down").absoluteString))
        try JSONEncoder().encode(style).write(to: file)
        do {
            _ = try await WidgetStyleImport.load(from: file, session: session)
            XCTFail("Partial style was accepted")
        } catch WidgetBackgroundStoreError.downloadFailed {}
        style.medium.background.fill = style.small.background.fill
        try JSONEncoder().encode(style).write(to: file)
        let draft = try await WidgetStyleImport.load(from: file, session: session)
        XCTAssertTrue(draft.containsBase64Images)
        XCTAssertFalse(draft.containsURLImages)
        XCTAssertEqual(draft.small.background.fill, draft.medium.background.fill)
    }

    func testImagePreviewHasSeparateLifetimeAndImageDefaultIsReversible() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = MetricResultImageStore(directoryURL: directory)
        let id = UUID()
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4))
        let image = renderer.image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        let live = try store.save(image: image, metricId: id)
        let previous = try XCTUnwrap(store.loadData(relativePath: live))
        var preview: MetricImagePreview? = MetricImagePreview(store: store)
        preview?.update(renderer.pngData { _ in })
        let draft = try XCTUnwrap(preview?.path)
        XCTAssertNotEqual(live, draft)
        preview = nil
        XCTAssertNil(store.loadData(relativePath: draft))
        XCTAssertEqual(store.loadData(relativePath: live), previous)
        guard case .base64 = try WidgetStyleImport.draftImage(image) else { return XCTFail("Expected in-memory draft") }
        var form = MetricFormView.VState(id: id, isNew: true)
        let original = form.widgetAppearance
        form.prepareAppearance(for: .image)
        XCTAssertTrue(form.widgetAppearance.small.background.usesResultImageAsBackground)
        form.prepareAppearance(for: .content)
        XCTAssertEqual(form.widgetAppearance, original)
    }
}

private final class FormResponseStub: URLProtocol {
    private var work: DispatchWorkItem?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { work?.cancel() }

    override func startLoading() {
        let url = request.url!
        let route = url.lastPathComponent
        if route == "fail" {
            client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
            return
        }
        let body = [
            "scalar": "870000", "invalid": "Unavailable", "empty": "",
            "data.csv": "value,labels;tags;group\n43,X;Y;Z\n34,P;Q;R"
        ][route] ?? #"{"temp":21}"#
        let response = HTTPURLResponse(url: url, statusCode: route == "down" ? 503 : 200, httpVersion: nil, headerFields: nil)!
        let send = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            let data = route == "image"
                ? UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).pngData { _ in }
                : Data(body.utf8)
            self.client?.urlProtocol(self, didLoad: data)
            self.client?.urlProtocolDidFinishLoading(self)
        }
        work = send
        DispatchQueue.main.asyncAfter(deadline: .now() + (route == "slow" ? 0.1 : 0), execute: send)
    }
}
