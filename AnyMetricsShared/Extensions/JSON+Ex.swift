import Foundation
import SwiftyJSON

extension JSON: ValueParser {
    public func parseValue(by rules: String, formatter: MetricFormatter? = nil) -> String? {
        guard let text = DocumentPath.value(for: rules, in: self) else { return nil }
        return formatter?.formatValue(text) ?? text
    }

    public func rawData() -> String? {
        self.rawString(.utf8, options: .prettyPrinted)
    }
}
