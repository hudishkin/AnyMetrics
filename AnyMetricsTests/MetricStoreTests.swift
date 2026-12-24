import Foundation
import Testing
import AnyMetricsShared
@testable import AnyMetrics

struct MetricStoreTests {
    @Test(arguments: [#""broken""#, "[]", "42", "false"])
    func malformedRulesDoNotEraseLibraryOnNextSave(_ rules: String) throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let damaged = UUID()
        let valid = UUID()
        let raw = """
        ["\(damaged)", {"id":"\(damaged)","type":"json","title":"Wind","measure":"km/h",
          "rules":\(rules),"result":"12","created":1000},
         "\(valid)", {"id":"\(valid)","type":"json","title":"Temperature","measure":"°C",
          "rules":{"parseRules":"current.temp"},"result":"21","created":2000}]
        """
        defaults.set(raw, forKey: "library")
        let store = MetricStore(defaults: defaults, key: "library")
        let loaded = store.metrics
        #expect(loaded.count == 2)
        #expect(loaded[valid]?.rules?.parseRules == "current.temp")
        #expect(loaded[valid]?.result == "21")
        #expect(loaded[damaged]?.rules == nil)
        #expect(loaded[damaged]?.result == "12")
        #expect(defaults.string(forKey: "library") == raw)

        let added = Metric(id: UUID(), title: "Humidity", measure: "%", type: .json)
        store.addMetric(metric: added, recordHistory: false)
        let saved = MetricStore(defaults: defaults, key: "library").metrics
        #expect(Set(saved.keys) == [damaged, valid, added.id])
        #expect(saved[valid] == loaded[valid])
        #expect(saved[damaged] == loaded[damaged])
    }

    @Test
    func importRejectsMalformedRules() {
        let file = """
        {"version":"0.3","payload":{"type":"json","title":"Wind","measure":"km/h","rules":"broken"}}
        """
        #expect(throws: DecodingError.self) {
            try JsonMetricParser().parse(data: Data(file.utf8))
        }
    }
}
