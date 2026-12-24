import Foundation
import SwiftyJSON

/// Dot-path language for structured documents (JSON and FeedFormats projections).
///
/// Segments are separated by `.`. Quote a segment with `"..."` when the key contains `.`.
/// Quotes only keep the segment whole: a quoted `"*count"` is still an operator and a quoted
/// `"0"` still indexes an array, exactly as on the server (`json.ts`).
///
/// Operators include filters, selectors, aggregates and `*[field=value].*one`.
/// Append ` | version` or ` | leadingNumber` to extract a value from the selected text.
public enum DocumentPath {

    // MARK: - Public API

    public static func resolve(_ path: String, in json: JSON) -> String {
        value(for: path, in: json) ?? "null"
    }

    /// The editor must distinguish a missing field from a literal JSON null.
    public static func resolveIfPresent(_ path: String, in json: JSON) -> String? {
        value(for: path, in: json, validate: true)
    }

    static func value(for path: String, in json: JSON, validate: Bool = false) -> String? {
        guard let expression = RuleExpression(path) else { return nil }
        return resolve(expression, in: json, validate: validate, now: Date())
    }

    static func resolve(_ expression: RuleExpression, in json: JSON, validate: Bool, now: Date) -> String? {
        guard let path = expression.path else { return nil }
        let text: String?
        if let selection = expression.selection {
            text = resolve(path, in: json, selection: selection, now: now)
        } else {
            text = resolveValue(
                segments: split(path), startIndex: 0, current: json, validate: validate || expression.isExtended
            )
        }
        return expression.extract(from: text)
    }

    /// Resolve a named record on every read. Do not reuse the sample index
    /// if the selected record has disappeared or is no longer unique.
    private static func resolve(_ path: String, in json: JSON, selection: RuleExpression.RowSelector, now: Date) -> String? {
        let segments = split(path)
        guard segments.indices.contains(selection.segment) else { return nil }
        let expected: String
        switch selection.predicate {
        case .equals(let value):
            expected = value
        case .today(let zone):
            guard let timeZone = TimeZone(identifier: zone) else { return nil }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let parts = calendar.dateComponents([.year, .month, .day], from: now)
            guard let y = parts.year, let m = parts.month, let d = parts.day else { return nil }
            expected = String(format: "%04d-%02d-%02d", y, m, d)
        }
        var current = json
        for segment in segments.prefix(selection.segment) {
            if let filter = parseFilter(segment) {
                current = applyFilter(filter, json: current)
            } else if let rows = current.array {
                let index: Int?
                switch segment {
                case "*last": index = rows.indices.last
                case "*first": index = rows.indices.first
                default: index = Int(segment)
                }
                guard let index, rows.indices.contains(index) else { return nil }
                current = rows[index]
            } else {
                guard current.type == .dictionary else { return nil }
                current = current[segment]
            }
        }
        guard let rows = current.array else { return nil }
        var match: JSON?
        records: for row in rows {
            var field = row
            for key in selection.keys {
                guard field.type == .dictionary else { continue records }
                field = field[key]
            }
            guard let string = field.string, string.utf8.elementsEqual(expected.utf8) else { continue }
            guard match == nil else { return nil }
            match = row
        }
        guard let match else { return nil }
        return resolveValue(segments: segments, startIndex: selection.segment + 1, current: match, validate: true)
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
        current: JSON,
        validate: Bool = false
    ) -> String? {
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
                    fromIndex: i + 1,
                    validate: validate
                )
            }

            if let filter = parseFilter(rule) {
                result = applyFilter(filter, json: result)
                continue
            }

            // A digit segment on an object is a key ("2026"), not an index.
            if rule.first?.isNumber == true, result.type != .dictionary, let index = Int(rule) {
                result = result[index]
            } else {
                result = result[rule]
            }
            if validate, result.error != nil { return nil }
        }
        return stringify(result)
    }

    /// Numbers print like JavaScript `Number#toString` so the server preview matches the widget.
    private static func stringify(_ json: JSON) -> String {
        json.type == .number ? numberString(doubleOf(json)) : String(describing: json)
    }

    /// NSDecimalNumber (long literals) rounds badly in doubleValue; strtod of its exact text matches JSON.parse.
    private static func doubleOf(_ json: JSON) -> Double {
        if let decimal = json.object as? NSDecimalNumber, let value = Double(decimal.stringValue) {
            return value
        }
        return json.doubleValue
    }

    /// Strict decimal literal, same grammar as the server (no `+`, `inf`, `nan`, hex).
    private static func strictDouble(_ text: String) -> Double? {
        guard text.range(of: #"^-?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?$"#, options: .regularExpression) != nil,
              let value = Double(text), value.isFinite else { return nil }
        return value
    }

    /// ECMAScript Number::toString layout over Swift's shortest round-trip digits.
    static func numberString(_ value: Double) -> String {
        guard value.isFinite else { return "null" }
        if value == 0 { return "0" }
        let text = abs(value).description
        let parts = text.split(separator: "e", maxSplits: 1)
        let exponent = parts.count == 2 ? Int(parts[1]) ?? 0 : 0
        let mantissa = parts[0].split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        var digits = String(mantissa[0]) + (mantissa.count == 2 ? String(mantissa[1]) : "")
        var point = mantissa[0].count + exponent
        while digits.first == "0" {
            digits.removeFirst()
            point -= 1
        }
        while digits.last == "0" { digits.removeLast() }
        let count = digits.count
        let body: String
        if count <= point, point <= 21 {
            body = digits + String(repeating: "0", count: point - count)
        } else if point > 0, point <= 21 {
            body = String(digits.prefix(point)) + "." + String(digits.dropFirst(point))
        } else if point > -6, point <= 0 {
            body = "0." + String(repeating: "0", count: -point) + digits
        } else {
            let power = point - 1
            let head = count == 1 ? digits : String(digits.prefix(1)) + "." + String(digits.dropFirst())
            body = head + "e" + (power < 0 ? "-" : "+") + String(abs(power))
        }
        return value < 0 ? "-" + body : body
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
            return valueStr.flatMap(strictDouble)
        }
    }

    private static func formatNumber(_ value: Double) -> String {
        value.isFinite ? numberString(value) : "0"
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
        fromIndex: Int,
        validate: Bool
    ) -> String? {
        guard let array = json.array, !array.isEmpty else {
            return stringify(json)
        }

        switch selector {
        case .count:
            return String(array.count)
        case .first:
            return resolveValue(segments: segments, startIndex: fromIndex, current: array[0], validate: validate)
        case .last:
            return resolveValue(segments: segments, startIndex: fromIndex, current: array[array.count - 1], validate: validate)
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
            let text = fieldValue.type == .number ? numberString(doubleOf(fieldValue)) : fieldValue.stringValue
            let lhsNumber = fieldValue.type == .number ? doubleOf(fieldValue) : fieldValue.double
            switch filter.op {
            case .equal:
                return text == filter.value
            case .notEqual:
                return text != filter.value
            case .greaterThan:
                guard let lhs = lhsNumber, let rhs = strictDouble(filter.value) else { return false }
                return lhs > rhs
            case .lessThan:
                guard let lhs = lhsNumber, let rhs = strictDouble(filter.value) else { return false }
                return lhs < rhs
            case .greaterOrEqual:
                guard let lhs = lhsNumber, let rhs = strictDouble(filter.value) else { return false }
                return lhs >= rhs
            case .lessOrEqual:
                guard let lhs = lhsNumber, let rhs = strictDouble(filter.value) else { return false }
                return lhs <= rhs
            }
        }
        return JSON(filtered)
    }
}

/// A compiled parseRules expression. Only the original string is stored.
struct RuleExpression: Sendable {
    struct RowSelector: Sendable {
        enum Predicate: Sendable {
            case equals(String)
            case today(in: String)
        }

        let segment: Int
        let keys: [String]
        let predicate: Predicate
    }

    enum TextOperation: String, Sendable {
        case version, leadingNumber

        private static let numberPattern = try? NSRegularExpression(
            pattern: #"^([+-]?[0-9]+(?:\.[0-9]+)?)\s+(?=[^\s0-9])"#
        )
        private static let versionPattern = try? NSRegularExpression(
            pattern: #"(?<![A-Za-z0-9_.-])[vV]?([0-9]+\.[0-9]+\.[0-9]+)(?![A-Za-z0-9_.-])"#
        )

        func extract(_ text: String) -> String? {
            let regex = switch self {
            case .leadingNumber: Self.numberPattern
            case .version: Self.versionPattern
            }
            guard let matches = regex?.matches(in: text, range: NSRange(text.startIndex..., in: text)),
                  matches.count == 1, let range = Range(matches[0].range(at: 1), in: text) else { return nil }
            return String(text[range])
        }
    }

    let path: String?
    let selection: RowSelector?
    let operation: TextOperation?

    var isExtended: Bool { selection != nil || operation != nil }

    func extract(from text: String?) -> String? {
        guard let text, let operation else { return text }
        return operation.extract(text)
    }

    init?(_ source: String?) {
        var path = source
        var operation: TextOperation?
        if let source, let range = Self.suffix(in: source) {
            let name = String(source[range].dropFirst(3))
            guard let parsed = TextOperation(rawValue: name) else { return nil }
            operation = parsed
            let base = String(source[..<range.lowerBound])
            guard !base.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  Self.suffix(in: base) == nil else { return nil }
            path = base
        }
        var selection: RowSelector?
        if let base = path, base.contains("*one") {
            var parts = Self.tokens(base, separator: ".")
            guard !parts.isEmpty else { return nil }
            if let end = parts.firstIndex(of: "*one") {
                guard end > 0, end == parts.lastIndex(of: "*one"),
                      let start = parts[..<end].lastIndex(where: { $0.hasPrefix("*[") }),
                      parts[end - 1].hasSuffix("]") else { return nil }
                let predicate = parts[start..<end].joined(separator: ".").dropFirst(2).dropLast()
                guard let match = Self.match(segment: start, predicate: String(predicate)) else { return nil }
                selection = match
                // The resolver requires exactly one match. It never falls back to this index.
                parts.replaceSubrange(start...end, with: ["0"])
                path = parts.joined(separator: ".")
            }
        }
        self.path = path
        self.selection = selection
        self.operation = operation
    }

    private static func suffix(in text: String) -> Range<String.Index>? {
        guard text.contains(" | ") else { return nil }
        return text.range(of: #" \| [A-Za-z][A-Za-z0-9_]*\z"#, options: .regularExpression)
    }

    // Preserve the source spelling of neighboring segments, including doubled quotes.
    private static func tokens(_ text: String, separator: Unicode.Scalar) -> [String] {
        var result = [String]()
        var quoted = false
        var start = text.startIndex
        let chars = text.unicodeScalars
        for index in chars.indices {
            if chars[index] == "\"" { quoted.toggle() }
            if !quoted && chars[index] == separator {
                result.append(String(chars[start..<index]))
                start = chars.index(after: index)
            }
        }
        guard !quoted else { return [] }
        result.append(String(chars[start...]))
        return result
    }

    private static func literal(_ raw: String) -> String? {
        if raw.hasPrefix("\"") {
            guard raw.count >= 2, raw.hasSuffix("\"") else { return nil }
            let inside = String(raw.dropFirst().dropLast())
            guard !inside.replacingOccurrences(of: "\"\"", with: "").contains("\"") else { return nil }
            return inside.replacingOccurrences(of: "\"\"", with: "\"")
        }
        guard !raw.isEmpty, raw.rangeOfCharacter(from: CharacterSet(charactersIn: "[]\"=<>!|")) == nil else { return nil }
        return raw
    }

    private static func match(segment: Int, predicate: String) -> RowSelector? {
        let pair = tokens(predicate, separator: "=")
        guard segment < 300, pair.count == 2 else { return nil }
        let fields = tokens(pair[0], separator: ".")
        let keys = fields.compactMap(literal)
        guard (1...4).contains(keys.count), keys.count == fields.count,
              keys.allSatisfy({ (1...64).contains($0.utf16.count) }) else { return nil }
        let raw = pair[1]
        if raw.hasPrefix("@") {
            guard raw.range(of: #"^@today\([A-Za-z0-9_+./-]{1,64}\)\z"#, options: .regularExpression) != nil else { return nil }
            return .init(segment: segment, keys: keys, predicate: .today(in: String(raw.dropFirst(7).dropLast())))
        }
        guard let value = literal(raw), (1...80).contains(value.utf16.count) else { return nil }
        return .init(segment: segment, keys: keys, predicate: .equals(value))
    }
}
