import Foundation
import AnyMetricsShared

enum GeneratedMetricAdapter {

    static func metric(from job: BuilderAPI.Job) -> Metric? {
        guard job.status == .completed, let result = job.result else { return nil }
        guard let url = URL(string: result.metric.request.url) else { return nil }
        let generated = result.metric
        let validation = result.validation
        let displayed = displayedValue(validation)
        return Metric(
            id: UUID(uuidString: generated.id) ?? UUID(),
            title: generated.title,
            measure: generated.measure,
            type: TypeMetric(rawValue: generated.type.rawValue) ?? .json,
            resultKind: MetricResultKind(rawValue: generated.resultKind.rawValue) ?? .content,
            result: displayed.result,
            resultWithError: displayed.failed,
            request: RequestData(
                headers: generated.request.headers,
                method: generated.request.method.rawValue,
                url: url,
                requestBody: generated.request.requestBody
            ),
            formatter: MetricValueFormatter(
                format: generated.formatter.format == .currency ? .currency : .none,
                length: generated.formatter.length,
                fraction: generated.formatter.fraction
            ),
            rules: ParseRules(
                parseRules: generated.rules.parseRules,
                type: ParseRules.RuleType(rawValue: generated.rules.type.rawValue) ?? .none,
                value: generated.rules.value,
                caseSensitive: generated.rules.caseSensitive
            ),
            schemaVersion: generated.schemaVersion ?? 1,
            pipeline: generated.pipeline,
            created: job.createdAt,
            updated: validation.validatedAt,
            author: generated.author ?? result.source.name,
            description: generated.description,
            website: (generated.website ?? result.source.website).flatMap(URL.init(string:)),
            interval: generated.interval
        )
    }

    /// Copy of a saved metric for `sourceMetric`. Headers stay off unless the user keeps them.
    static func metricInput(from metric: Metric, includeHeaders: Bool) -> BuilderAPI.MetricInput {
        let request: BuilderAPI.MetricRequestInput? = metric.request.map { data in
            BuilderAPI.MetricRequestInput(
                url: data.url.absoluteString,
                method: data.method,
                headers: includeHeaders && !data.headers.isEmpty ? data.headers : nil,
                timeout: data.timeout,
                requestBody: data.requestBody
            )
        }
        let formatter: BuilderAPI.Formatter? = metric.formatter.map {
            BuilderAPI.Formatter(
                format: $0.format == .currency ? .currency : .none,
                fraction: $0.fraction,
                length: $0.length
            )
        }
        let rules: BuilderAPI.RulesInput? = metric.rules.map {
            BuilderAPI.RulesInput(
                type: BuilderAPI.Rules.Kind(rawValue: $0.type.rawValue) ?? .none,
                parseRules: $0.parseRules,
                value: $0.value,
                caseSensitive: $0.caseSensitive
            )
        }
        return BuilderAPI.MetricInput(
            id: metric.id.uuidString.lowercased(),
            title: metric.title,
            measure: metric.measure,
            type: BuilderAPI.GeneratedMetric.Kind(rawValue: metric.type.rawValue) ?? .json,
            resultKind: BuilderAPI.GeneratedMetric.ResultKind(rawValue: metric.resultKind.rawValue),
            interval: metric.interval,
            request: request,
            formatter: formatter,
            rules: rules,
            schemaVersion: metric.schemaVersion > 1 ? metric.schemaVersion : nil,
            pipeline: metric.pipeline,
            author: metric.author,
            description: metric.description,
            website: metric.website?.absoluteString
        )
    }

    private static func displayedValue(_ validation: BuilderAPI.Validation) -> (result: String, failed: Bool) {
        if validation.valueKind == .status {
            return ("", validation.status == false)
        }
        let sample = validation.sampleValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !sample.isEmpty {
            return (sample, false)
        }
        return (validation.rawValue ?? "", false)
    }
}
