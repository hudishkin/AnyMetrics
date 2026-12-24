import Foundation
import AnyMetricsShared

enum GeneratedMetricAdapter {

    static func metric(from job: BuilderAPI.Job) -> Metric? {
        if job.status == .completed, let result = job.result {
            let displayed = displayedValue(result.validation)
            return makeMetric(
                generated: result.metric,
                requiredCsvFeatures: result.requiredCsvFeatures,
                result: displayed.result,
                failed: displayed.failed,
                created: job.createdAt,
                updated: result.validation.validatedAt,
                author: result.metric.author ?? result.source.name,
                website: result.metric.website ?? result.source.website
            )
        }
        // The source exists, but a key is still missing. Show the card with no value.
        guard needsAuthorization(job), let generated = job.draft?.metric else { return nil }
        return makeMetric(
            generated: generated,
            result: "",
            failed: false,
            created: job.createdAt,
            updated: job.createdAt,
            author: generated.author,
            website: generated.website
        )
    }

    /// Failed job that still has a draft because the source needs credentials.
    static func needsAuthorization(_ job: BuilderAPI.Job) -> Bool {
        guard job.status == .failed, job.draft != nil else { return false }
        if job.error?.code == "AUTH_REQUIRED" { return true }
        switch job.requirement?.kind {
        case .apiKey, .account:
            return true
        case .other, nil:
            return false
        }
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
            if $0.type == .none { return BuilderAPI.RulesInput(parseRules: $0.parseRules) }
            return BuilderAPI.RulesInput(
                type: BuilderAPI.Rules.Kind(rawValue: $0.type.rawValue),
                parseRules: $0.parseRules,
                value: $0.value,
                caseSensitive: $0.caseSensitive ? true : nil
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

    private static func makeMetric(
        generated: BuilderAPI.GeneratedMetric,
        requiredCsvFeatures: [String]? = nil,
        result: String,
        failed: Bool,
        created: Date,
        updated: Date?,
        author: String?,
        website: String?
    ) -> Metric? {
        guard let url = URL(string: generated.request.url) else { return nil }
        return Metric(
            id: UUID(uuidString: generated.id) ?? UUID(),
            title: generated.title,
            measure: generated.measure,
            type: TypeMetric(rawValue: generated.type.rawValue) ?? .json,
            resultKind: MetricResultKind(rawValue: generated.resultKind.rawValue) ?? .content,
            result: result,
            resultWithError: failed,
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
            legacyCSV: generated.type == .csv ? requiredCsvFeatures?.isEmpty : nil,
            pipeline: generated.pipeline,
            created: created,
            updated: updated,
            author: author,
            description: generated.description,
            website: website.flatMap(URL.init(string:)),
            interval: generated.interval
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
