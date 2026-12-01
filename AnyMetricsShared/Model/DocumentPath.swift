import Foundation
import SwiftyJSON

/// Dot-path language for structured documents (JSON and FeedFormats projections).
///
/// Segments are separated by `.`. Quote a segment with `"..."` when the key contains
/// `.`, spaces, `*`, `[`, `]`, `"`, or looks like an index / operator.
///
/// Operators: `*+`, `*avg`, `*min`, `*max`, `*first`, `*last`, `*count`, `*[field<op>value]`.
public enum DocumentPath {

    // MARK: - Public API

    public static func resolve(_ path: String, in json: JSON) -> String {
        let segments = split(path)
        return resolveValue(segments: segments, startIndex: 0, current: json)
    }

    /// Split a path into segments, respecting `"quoted"` parts (escape `""` inside quotes).
    public static func split(_ path: String) -> [String] {
        guard !path.isEmpty else { return [] }

        var segments: [String] = []
        var current = ""
        var inQuotes = false
        var index = path.startIndex

        while index < path.endIndex {
            let character = path[index]
            if character == "\"" {
                if inQuotes {
                    let next = path.index(after: index)
                    if next < path.endIndex, path[next] == "\"" {
                        current.append("\"")
                        index = path.index(after: next)
                        continue
                    }
                    inQuotes = false
                    index = next
                    continue
                } else if current.isEmpty {
                    inQuotes = true
                    index = path.index(after: index)
                    continue
                }
            }

            if character == ".", !inQuotes {
                segments.append(current)
                current = ""
                index = path.index(after: index)
                continue
            }

            current.append(character)
            index = path.index(after: index)
        }

        segments.append(current)
        return segments
    }

    public static func needsQuoting(_ segment: String) -> Bool {
        if segment.isEmpty { return true }
        if segment.contains(where: { ".$[]\"* ".contains($0) }) { return true }
        if segment.first?.isNumber == true { return true }
        if segment.hasPrefix("*") { return true }
        return false
    }

    public static func escapeSegment(_ segment: String) -> String {
        guard needsQuoting(segment) else { return segment }
        let escaped = segment.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }

    public static func append(_ path: String, segment: String) -> String {
        let escaped = escapeSegment(segment)
        return path.isEmpty ? escaped : "\(path).\(escaped)"
    }

    public static func appendIndex(_ path: String, index: Int) -> String {
        let segment = String(index)
        return path.isEmpty ? segment : "\(path).\(segment)"
    }

    // MARK: - Operators

    private enum AggregateOperation: String {
        case sum = "*+"
        case avg = "*avg"
        case min = "*min"
        case max = "*max"
    }

    private enum ElementSelector: String {
        case first = "*first"
        case last = "*last"
        case count = "*count"
    }

    private enum FilterOperator {
        case equal
        case notEqual
        case greaterThan
        case lessThan
        case greaterOrEqual
        case lessOrEqual
    }

    private struct ArrayFilter {
        let field: String
        let op: FilterOperator
        let value: String
    }

    // MARK: - Resolve

    private static func resolveValue(
        segments: [String],
        startIndex: Int,
        current: JSON
    ) -> String {
        var result = current
        for i in startIndex..<segments.count {
            let rule = segments[i]

            if let operation = AggregateOperation(rawValue: rule) {
                return applyAggregate(
                    operation,
                    json: result,
                    segments: segments,
                    fromIndex: i + 1
                )
            }

            if let selector = ElementSelector(rawValue: rule) {
                return applySelector(
                    selector,
                    json: result,
                    segments: segments,
                    fromIndex: i + 1
                )
            }

            if let filter = parseFilter(rule) {
                result = applyFilter(filter, json: result)
                continue
            }

            if rule.first?.isNumber == true, let index = Int(rule) {
                result = result[index]
            } else {
                result = result[rule]
            }
        }
        return String(describing: result)
    }

    // MARK: - Aggregate

    private static func collectValues(
        json: JSON,
        segments: [String],
        fromIndex: Int
    ) -> [Double] {
        guard let array = json.array else { return [] }
        return array.compactMap { element in
            let valueStr = resolveValue(
                segments: segments,
                startIndex: fromIndex,
                current: element
            )
            return Double(valueStr)
        }
    }

    private static func formatNumber(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(value))
            : String(value)
    }

    private static func applyAggregate(
        _ operation: AggregateOperation,
        json: JSON,
        segments: [String],
        fromIndex: Int
    ) -> String {
        let values = collectValues(json: json, segments: segments, fromIndex: fromIndex)
        guard !values.isEmpty else { return "0" }

        switch operation {
        case .sum:
            return formatNumber(values.reduce(0, +))
        case .avg:
            return formatNumber(values.reduce(0, +) / Double(values.count))
        case .min:
            return formatNumber(values.min()!)
        case .max:
            return formatNumber(values.max()!)
        }
    }

    // MARK: - Element Selectors

    private static func applySelector(
        _ selector: ElementSelector,
        json: JSON,
        segments: [String],
        fromIndex: Int
    ) -> String {
        guard let array = json.array, !array.isEmpty else {
            return String(describing: json)
        }

        switch selector {
        case .count:
            return String(array.count)
        case .first:
            return resolveValue(segments: segments, startIndex: fromIndex, current: array[0])
        case .last:
            return resolveValue(segments: segments, startIndex: fromIndex, current: array[array.count - 1])
        }
    }

    // MARK: - Filter

    private static func parseFilter(_ rule: String) -> ArrayFilter? {
        guard rule.hasPrefix("*["), rule.hasSuffix("]") else { return nil }
        let content = String(rule.dropFirst(2).dropLast(1))

        let operators: [(String, FilterOperator)] = [
            ("!=", .notEqual),
            (">=", .greaterOrEqual),
            ("<=", .lessOrEqual),
            (">", .greaterThan),
            ("<", .lessThan),
            ("=", .equal)
        ]

        for (symbol, op) in operators {
            if let range = content.range(of: symbol) {
                let field = String(content[content.startIndex..<range.lowerBound])
                let value = String(content[range.upperBound...])
                guard !field.isEmpty else { continue }
                return ArrayFilter(field: field, op: op, value: value)
            }
        }
        return nil
    }

    private static func applyFilter(_ filter: ArrayFilter, json: JSON) -> JSON {
        guard let array = json.array else { return json }
        let filtered = array.filter { element in
            let fieldValue = element[filter.field]
            switch filter.op {
            case .equal:
                return fieldValue.stringValue == filter.value
            case .notEqual:
                return fieldValue.stringValue != filter.value
            case .greaterThan:
                guard let lhs = fieldValue.double, let rhs = Double(filter.value) else { return false }
                return lhs > rhs
            case .lessThan:
                guard let lhs = fieldValue.double, let rhs = Double(filter.value) else { return false }
                return lhs < rhs
            case .greaterOrEqual:
                guard let lhs = fieldValue.double, let rhs = Double(filter.value) else { return false }
                return lhs >= rhs
            case .lessOrEqual:
                guard let lhs = fieldValue.double, let rhs = Double(filter.value) else { return false }
                return lhs <= rhs
            }
        }
        return JSON(filtered)
    }
}
