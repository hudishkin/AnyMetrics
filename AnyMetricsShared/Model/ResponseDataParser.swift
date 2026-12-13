import Foundation
import SwiftSoup
import SwiftyJSON

public protocol ValueParser {
    func parseValue(by rules: String, formatter: MetricFormatter?) -> String?
    func rawData() -> String?
}

public extension ParseRules {
    func parse(_ value: String) -> ParseResult {
        switch self.type {
        case .none:
            return .value(value)
        case .equal:
            guard let eqString = self.value else { return .status(false) }
            let matches = caseSensitive
                ? eqString == value
                : eqString.lowercased() == value.lowercased()
            return .status(matches)
        case .contains:
            guard let containsString = self.value, !containsString.isEmpty else { return .status(false) }
            let matches = caseSensitive
                ? value.contains(containsString)
                : value.lowercased().contains(containsString.lowercased())
            return .status(matches)
        }
    }
}

final class MetricResponseParser {
    enum ParserError: Error {
        case parseFailed
    }

    let type: TypeMetric
    let formatter: MetricValueFormatter
    let rules: ParseRules
    let pipeline: TransformPipeline?

    init(
        type: TypeMetric,
        formatter: MetricValueFormatter,
        rules: ParseRules,
        pipeline: TransformPipeline? = nil
    ) {
        self.type = type
        self.formatter = formatter
        self.rules = rules
        self.pipeline = pipeline
    }

    func parse(_ data: Data?, contentType: String? = nil, url: URL? = nil) throws -> ParseResult {
        switch type {
        case .checkStatus:
            return .status(true)
        case .json:
            return try parseJSONLike(data, contentType: contentType, url: url)
        case .csv, .rss, .atom, .xml:
            return try parseStructuredFeed(data, declared: type)
        case .web:
            guard let value = valueFromHTML(data, rules: rules.parseRules ?? "", formatter: formatter) else {
                throw ParserError.parseFailed
            }
            return rules.parse(value)
        }
    }

    private func parseJSONLike(_ data: Data?, contentType: String?, url: URL?) throws -> ParseResult {
        // Auto-detect feed/csv when the recipe still says json but body is not JSON.
        if let data,
           let kind = FeedFormats.detect(data: data, contentType: contentType, url: url),
           (try? JSON(data: data, options: .fragmentsAllowed)) == nil {
            return try parseStructuredFeed(data, declared: typeMetric(for: kind))
        }
        return try parseJSONData(data)
    }

    private func parseStructuredFeed(_ data: Data?, declared: TypeMetric) throws -> ParseResult {
        guard let data else { throw ParserError.parseFailed }
        let kind: FeedFormats.Kind
        switch declared {
        case .csv: kind = .csv
        case .rss: kind = .rss
        case .atom: kind = .atom
        case .xml: kind = .xml
        default:
            guard let detected = FeedFormats.detect(data: data) else { throw ParserError.parseFailed }
            kind = detected
        }
        let jsonData = try FeedFormats.jsonData(from: data, kind: kind)
        return try parseJSONData(jsonData)
    }

    private func parseJSONData(_ data: Data?) throws -> ParseResult {
        if let pipeline, pipeline.schemaVersion >= 2, !pipeline.transforms.isEmpty {
            guard let data,
                  let object = try? JSONSerialization.jsonObject(with: data) else {
                throw ParserError.parseFailed
            }
            switch TransformPipelineEvaluator.evaluate(data: object, pipeline: pipeline) {
            case .value(let text):
                return rules.parse(formatter.formatValue(text))
            case .failed:
                throw ParserError.parseFailed
            }
        }
        guard let value = valueFromJSON(data, rules: rules.parseRules, formatter: formatter) else {
            throw ParserError.parseFailed
        }
        return rules.parse(value)
    }

    private func valueFromJSON(
        _ data: Data?,
        rules: String?,
        formatter: MetricFormatter?) -> String? {
        guard let data = data else { return "" }
        // Bare scalars (`870000`, `"ok"`) parse like the server's JSON.parse.
        if let json = try? JSON(data: data, options: .fragmentsAllowed), let rules = rules {
            return json.parseValue(by: rules, formatter: formatter)
        }
        return String(decoding: data, as: UTF8.self)
    }

    private func valueFromHTML(
        _ data: Data?,
        rules: String,
        formatter: MetricFormatter?) -> String? {
        guard
            let data = data,
            let document = try? SwiftSoup.parse(String(decoding: data, as: UTF8.self))
        else { return nil }
        return document.parseValue(by: rules, formatter: formatter)
    }

    private func typeMetric(for kind: FeedFormats.Kind) -> TypeMetric {
        switch kind {
        case .csv: return .csv
        case .rss: return .rss
        case .atom: return .atom
        case .xml: return .xml
        }
    }
}
