import Foundation
import SwiftyJSON

extension JSON: ValueParser {
    public func parseValue(by rules: String, formatter: MetricFormatter? = nil) -> String? {
        let result = DocumentPath.resolve(rules, in: self)
        if let formatter = formatter {
            return formatter.formatValue(result)
        }
        return result
    }

    public func rawData() -> String? {
        self.rawString(.utf8, options: .prettyPrinted)
    }
}
