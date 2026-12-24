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

private extension ParseRules.TextPart {
    func extract(_ text: String) throws -> String {
        let pattern: String
        switch self {
        case .leadingNumber:
            pattern = #"^([+-]?[0-9]+(?:\.[0-9]+)?)\s+(?=[^\s0-9])"#
        case .version:
            pattern = #"(?<![A-Za-z0-9_.-])[vV]?([0-9]+\.[0-9]+\.[0-9]+)(?![A-Za-z0-9_.-])"#
        }
        let regex = try NSRegularExpression(pattern: pattern)
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard matches.count == 1, let range = Range(matches[0].range(at: 1), in: text) else {
            throw MetricResponseDocument.EvaluationError.missingField
        }
        return String(text[range])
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
    let schemaVersion: Int
    let legacyCSV: Bool

    convenience init(metric: Metric) {
        self.init(
            type: metric.type, formatter: metric.formatter ?? .default, rules: metric.rules ?? .default,
            pipeline: metric.pipeline, schemaVersion: metric.schemaVersion, legacyCSV: metric.legacyCSV
        )
    }

    init(
        type: TypeMetric,
        formatter: MetricValueFormatter,
        rules: ParseRules,
        pipeline: TransformPipeline? = nil,
        schemaVersion: Int = 2,
        legacyCSV: Bool = false
    ) {
        self.type = type
        self.formatter = formatter
        self.rules = rules
        self.pipeline = pipeline
        self.schemaVersion = schemaVersion
        self.legacyCSV = legacyCSV
    }

    func parse(_ data: Data?, contentType: String? = nil, url: URL? = nil) throws -> ParseResult {
        if rules.record != nil || rules.textPart != nil {
            guard schemaVersion >= 2, data != nil, type != .checkStatus, pipeline == nil else { throw ParserError.parseFailed }
        }
        if type == .checkStatus { return .status(true) }
        guard let data else {
            if type == .json, pipeline == nil { return rules.parse("") }
            throw ParserError.parseFailed
        }
        let document = try MetricResponseDocument(
            data: data, type: type, contentType: contentType, url: url, schemaVersion: schemaVersion, legacyCSV: legacyCSV
        )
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
    private let schemaVersion: Int

    public init(
        data: Data, type: TypeMetric, contentType: String? = nil, url: URL? = nil,
        schemaVersion: Int = 2, legacyCSV: Bool = false
    ) throws {
        self.schemaVersion = schemaVersion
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
            guard let detected = FeedFormats.detect(data: data, contentType: contentType, url: url, legacyCSV: schemaVersion < 2 || legacyCSV) else {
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
        let projected = try FeedFormats.jsonData(from: data, kind: kind, legacyCSV: schemaVersion < 2 || legacyCSV)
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
        validatePath: Bool = false,
        now: Date = Date()
    ) throws -> ParseResult {
        let enhanced = rules.record != nil || rules.textPart != nil
        guard !enhanced || (schemaVersion >= 2 && pipeline == nil && rules.parseRules != nil) else {
            throw FetcherError.parseFailed
        }
        let value: String
        switch body {
        case .text(let text):
            guard !enhanced, !validatePath, pipeline?.transforms.isEmpty != false else { throw FetcherError.parseFailed }
            return rules.parse(text)
        case .html(let document):
            guard rules.record == nil, let text = document.parseValue(by: rules.parseRules ?? "") else { throw FetcherError.parseFailed }
            value = text
        case .json(let json, let data):
            if let pipeline, pipeline.schemaVersion >= 2, !pipeline.transforms.isEmpty {
                guard case .value(let text) = TransformPipelineEvaluator.evaluate(data: json.object, pipeline: pipeline)
                else { throw FetcherError.parseFailed }
                value = text
            } else if let path = rules.parseRules {
                if let record = rules.record {
                    guard let text = DocumentPath.resolve(path, in: json, record: record, now: now)
                    else { throw EvaluationError.missingField }
                    value = text
                } else if validatePath || enhanced {
                    guard let text = DocumentPath.resolveIfPresent(path, in: json) else { throw EvaluationError.missingField }
                    value = text
                } else {
                    value = DocumentPath.resolve(path, in: json)
                }
            } else {
                return rules.parse(String(decoding: data, as: UTF8.self))
            }
        }
        let extracted = try rules.textPart?.extract(value) ?? value
        return rules.parse(formatter.formatValue(extracted))
    }

    public enum EvaluationError: Error { case missingField }
}
