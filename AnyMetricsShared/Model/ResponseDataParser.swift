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
        if type == .checkStatus { return .status(true) }
        guard let data else {
            if type == .json, pipeline == nil { return rules.parse("") }
            throw ParserError.parseFailed
        }
        let document = try MetricResponseDocument(data: data, type: type, contentType: contentType, url: url)
        return try document.evaluate(rules: rules, formatter: formatter, pipeline: pipeline)
    }
}

/// A decoded response can be evaluated repeatedly while the user edits a rule.
public struct MetricResponseDocument {
    private enum Body {
        case json(JSON, Data)
        case html(Document)
        case text(String)
    }

    private let body: Body

    public init(data: Data, type: TypeMetric, contentType: String? = nil, url: URL? = nil) throws {
        let kind: FeedFormats.Kind
        switch type {
        case .web:
            body = .html(try SwiftSoup.parse(String(decoding: data, as: UTF8.self)))
            return
        case .json:
            if let json = try? JSON(data: data, options: .fragmentsAllowed) {
                body = .json(json, data)
                return
            }
            guard let detected = FeedFormats.detect(data: data, contentType: contentType, url: url) else {
                // Older recipes can intentionally display a raw text response.
                body = .text(String(decoding: data, as: UTF8.self))
                return
            }
            kind = detected
        case .csv: kind = .csv
        case .rss: kind = .rss
        case .atom: kind = .atom
        case .xml: kind = .xml
        case .checkStatus: throw FetcherError.parseFailed
        }
        let projected = try FeedFormats.jsonData(from: data, kind: kind)
        body = .json(try JSON(data: projected), projected)
    }

    public var isScalar: Bool {
        guard case .json(let json, _) = body else { return false }
        return json.type != .array && json.type != .dictionary
    }

    public var displayText: String? {
        switch body {
        case .html(let document): return document.rawData()
        case .json(let json, let data):
            return isScalar ? String(decoding: data, as: UTF8.self) : json.rawData()
        case .text: return nil
        }
    }

    public func evaluate(
        rules: ParseRules,
        formatter: MetricValueFormatter,
        pipeline: TransformPipeline?,
        validatePath: Bool = false
    ) throws -> ParseResult {
        let value: String
        switch body {
        case .text(let text):
            guard !validatePath, pipeline?.transforms.isEmpty != false else { throw FetcherError.parseFailed }
            return rules.parse(text)
        case .html(let document):
            guard let text = document.parseValue(by: rules.parseRules ?? "") else { throw FetcherError.parseFailed }
            value = text
        case .json(let json, let data):
            if let pipeline, pipeline.schemaVersion >= 2, !pipeline.transforms.isEmpty {
                guard case .value(let text) = TransformPipelineEvaluator.evaluate(data: json.object, pipeline: pipeline)
                else { throw FetcherError.parseFailed }
                value = text
            } else if let path = rules.parseRules {
                if validatePath {
                    guard let text = DocumentPath.resolveIfPresent(path, in: json) else { throw EvaluationError.missingField }
                    value = text
                } else {
                    value = DocumentPath.resolve(path, in: json)
                }
            } else {
                return rules.parse(String(decoding: data, as: UTF8.self))
            }
        }
        return rules.parse(formatter.formatValue(value))
    }

    public enum EvaluationError: Error { case missingField }
}
