import Foundation
import SwiftSoup

extension Document: ValueParser {
    public func parseValue(by rules: String, formatter: MetricFormatter? = nil) -> String? {
        guard let matches = try? select(rules), let element = matches.last() else { return nil }
        // :contains is a substring search. Check the actual label and
        // reject ambiguous rows instead of silently picking the last one.
        if rules.contains("tr:has("), rules.contains(":contains("),
           let regex = try? NSRegularExpression(pattern: #"tr:has\((?:th|td):nth-child\(([1-9][0-9]{0,2})\):contains\(([\p{L}\d][\p{L}\p{M}\d _-]{1,63})\)\)"#),
           let found = regex.firstMatch(in: rules, range: NSRange(rules.startIndex..., in: rules)) {
            guard matches.size() == 1,
                  let columnRange = Range(found.range(at: 1), in: rules),
                  let labelRange = Range(found.range(at: 2), in: rules),
                  let column = Int(rules[columnRange]),
                  let row = element.parents().array().first(where: { $0.tagName() == "tr" }) else { return nil }
            let cells = row.children().array().filter { ["td", "th"].contains($0.tagName()) }
            guard cells.indices.contains(column - 1),
                  let label = try? cells[column - 1].text(trimAndNormaliseWhitespace: true),
                  label.lowercased() == rules[labelRange].lowercased() else { return nil }
        }
        let stringValue = try? element.text(trimAndNormaliseWhitespace: true)
        if let formatter = formatter, let value = stringValue {
            return formatter.formatValue(value)
        }
        return stringValue
    }

    public func rawData() -> String? {
        try? self.outerHtml()
    }
}
