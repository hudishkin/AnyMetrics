import Foundation

/// Declarative extract + transform pipeline (schemaVersion 2). Parity with
/// `AnyMetricsAPI/src/metrics/parser/transforms.ts`.
public struct TransformPipeline: Hashable, Sendable, Codable {
    public var schemaVersion: Int
    public var extract: Extract?
    public var transforms: [TransformOp]

    public struct Extract: Hashable, Sendable, Codable {
        public var path: String

        public init(path: String) {
            self.path = path
        }
    }

    public init(schemaVersion: Int = 2, extract: Extract? = nil, transforms: [TransformOp] = []) {
        self.schemaVersion = schemaVersion
        self.extract = extract
        self.transforms = transforms
    }
}

public enum TransformOp: Hashable, Sendable, Codable {
    case filterTime(field: String, window: TimeWindow, timezone: String)
    case count
    case sort(field: String, order: SortOrder)
    case latest(field: String)
    case sum(field: String)
    case avg(field: String)
    case min(field: String)
    case max(field: String)
    case arithmetic(expression: ArithmeticExpression, left: String, right: String)
    case percentageChange(from: String, to: String)
    case dateDifference(from: String, to: String, unit: DateDiffUnit)
    case unitConversion(from: String, to: String, factor: Double)

    public enum TimeWindow: String, Hashable, Sendable, Codable {
        case today, yesterday, thisWeek = "this_week"
    }

    public enum SortOrder: String, Hashable, Sendable, Codable {
        case asc, desc
    }

    public enum ArithmeticExpression: String, Hashable, Sendable, Codable {
        case divide, multiply, add, subtract
    }

    public enum DateDiffUnit: String, Hashable, Sendable, Codable {
        case days
    }

    private enum CodingKeys: String, CodingKey {
        case op, field, window, timezone, order, expression, left, right, from, to, unit, factor
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let op = try container.decode(String.self, forKey: .op)
        switch op {
        case "filterTime":
            self = .filterTime(
                field: try container.decode(String.self, forKey: .field),
                window: try container.decode(TimeWindow.self, forKey: .window),
                timezone: try container.decode(String.self, forKey: .timezone)
            )
        case "count":
            self = .count
        case "sort":
            self = .sort(
                field: try container.decode(String.self, forKey: .field),
                order: try container.decode(SortOrder.self, forKey: .order)
            )
        case "latest":
            self = .latest(field: try container.decode(String.self, forKey: .field))
        case "sum":
            self = .sum(field: try container.decode(String.self, forKey: .field))
        case "avg":
            self = .avg(field: try container.decode(String.self, forKey: .field))
        case "min":
            self = .min(field: try container.decode(String.self, forKey: .field))
        case "max":
            self = .max(field: try container.decode(String.self, forKey: .field))
        case "arithmetic":
            self = .arithmetic(
                expression: try container.decode(ArithmeticExpression.self, forKey: .expression),
                left: try container.decode(String.self, forKey: .left),
                right: try container.decode(String.self, forKey: .right)
            )
        case "percentageChange":
            self = .percentageChange(
                from: try container.decode(String.self, forKey: .from),
                to: try container.decode(String.self, forKey: .to)
            )
        case "dateDifference":
            self = .dateDifference(
                from: try container.decode(String.self, forKey: .from),
                to: try container.decode(String.self, forKey: .to),
                unit: try container.decode(DateDiffUnit.self, forKey: .unit)
            )
        case "unitConversion":
            self = .unitConversion(
                from: try container.decode(String.self, forKey: .from),
                to: try container.decode(String.self, forKey: .to),
                factor: try container.decode(Double.self, forKey: .factor)
            )
        default:
            throw DecodingError.dataCorruptedError(forKey: .op, in: container, debugDescription: "Unknown transform op \(op)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .filterTime(let field, let window, let timezone):
            try container.encode("filterTime", forKey: .op)
            try container.encode(field, forKey: .field)
            try container.encode(window, forKey: .window)
            try container.encode(timezone, forKey: .timezone)
        case .count:
            try container.encode("count", forKey: .op)
        case .sort(let field, let order):
            try container.encode("sort", forKey: .op)
            try container.encode(field, forKey: .field)
            try container.encode(order, forKey: .order)
        case .latest(let field):
            try container.encode("latest", forKey: .op)
            try container.encode(field, forKey: .field)
        case .sum(let field):
            try container.encode("sum", forKey: .op)
            try container.encode(field, forKey: .field)
        case .avg(let field):
            try container.encode("avg", forKey: .op)
            try container.encode(field, forKey: .field)
        case .min(let field):
            try container.encode("min", forKey: .op)
            try container.encode(field, forKey: .field)
        case .max(let field):
            try container.encode("max", forKey: .op)
            try container.encode(field, forKey: .field)
        case .arithmetic(let expression, let left, let right):
            try container.encode("arithmetic", forKey: .op)
            try container.encode(expression, forKey: .expression)
            try container.encode(left, forKey: .left)
            try container.encode(right, forKey: .right)
        case .percentageChange(let from, let to):
            try container.encode("percentageChange", forKey: .op)
            try container.encode(from, forKey: .from)
            try container.encode(to, forKey: .to)
        case .dateDifference(let from, let to, let unit):
            try container.encode("dateDifference", forKey: .op)
            try container.encode(from, forKey: .from)
            try container.encode(to, forKey: .to)
            try container.encode(unit, forKey: .unit)
        case .unitConversion(let from, let to, let factor):
            try container.encode("unitConversion", forKey: .op)
            try container.encode(from, forKey: .from)
            try container.encode(to, forKey: .to)
            try container.encode(factor, forKey: .factor)
        }
    }
}

public enum TransformEvaluation: Sendable {
    case value(String)
    case failed(code: String, message: String)
}

public enum TransformPipelineEvaluator {
    public static let maxSteps = 8

    public static func evaluate(
        data: Any,
        pipeline: TransformPipeline,
        clock: Date = Date()
    ) -> TransformEvaluation {
        guard pipeline.schemaVersion == 2 else {
            return .failed(code: "UNSUPPORTED_RUNTIME", message: "Transform schemaVersion must be 2.")
        }
        guard pipeline.transforms.count <= maxSteps else {
            return .failed(code: "TRANSFORM_FAILED", message: "Too many transform steps.")
        }

        var current: Any = pipeline.extract.map { pathGet(data, path: $0.path) ?? NSNull() } ?? data
        for step in pipeline.transforms {
            switch apply(current, step: step, clock: clock) {
            case .ok(let next):
                current = next
            case .failed(let code, let message):
                return .failed(code: code, message: message)
            }
        }

        if let number = asNumber(current) {
            return .value(formatNumber(number))
        }
        if let text = current as? String {
            return .value(text)
        }
        if current is [Any] {
            return .failed(code: "TRANSFORM_FAILED", message: "Pipeline ended on an array, not a scalar.")
        }
        if current is NSNull {
            return .failed(code: "TRANSFORM_FAILED", message: "Pipeline produced null.")
        }
        return .failed(code: "TRANSFORM_FAILED", message: "Pipeline did not produce a scalar.")
    }

    private enum StepResult {
        case ok(Any)
        case failed(code: String, message: String)
    }

    private static func apply(_ current: Any, step: TransformOp, clock: Date) -> StepResult {
        switch step {
        case .count:
            guard let array = current as? [Any] else {
                return .failed(code: "TRANSFORM_FAILED", message: "count requires an array.")
            }
            return .ok(array.count)

        case .sum(let field), .avg(let field), .min(let field), .max(let field):
            guard let array = current as? [Any] else {
                return .failed(code: "TRANSFORM_FAILED", message: "aggregate requires an array.")
            }
            let nums = array.compactMap { asNumber(pathGet($0, path: field)) }
            if nums.isEmpty { return .ok(0) }
            switch step {
            case .sum: return .ok(nums.reduce(0, +))
            case .avg: return .ok(nums.reduce(0, +) / Double(nums.count))
            case .min: return .ok(nums.min() ?? 0)
            case .max: return .ok(nums.max() ?? 0)
            default: return .failed(code: "TRANSFORM_FAILED", message: "unreachable")
            }

        case .sort(let field, let order):
            guard let array = current as? [Any] else {
                return .failed(code: "TRANSFORM_FAILED", message: "sort requires an array.")
            }
            let sorted = array.sorted { left, right in
                let a = stringValue(pathGet(left, path: field))
                let b = stringValue(pathGet(right, path: field))
                let cmp = a.compare(b, options: .numeric)
                return order == .asc ? cmp == .orderedAscending : cmp == .orderedDescending
            }
            return .ok(sorted)

        case .latest(let field):
            guard let array = current as? [Any], !array.isEmpty else {
                return .failed(code: "TRANSFORM_FAILED", message: "latest requires a non-empty array.")
            }
            let sorted = array.sorted { left, right in
                let a = stringValue(pathGet(left, path: field))
                let b = stringValue(pathGet(right, path: field))
                return a.compare(b, options: .numeric) == .orderedDescending
            }
            return .ok(sorted[0])

        case .filterTime(let field, let window, let timezone):
            guard let array = current as? [Any] else {
                return .failed(code: "TRANSFORM_FAILED", message: "filterTime requires an array.")
            }
            let bounds = windowBounds(window, timezone: timezone, clock: clock)
            let filtered = array.filter { row in
                guard let raw = pathGet(row, path: field) else { return false }
                guard let date = parseDate(raw) else { return false }
                let t = date.timeIntervalSince1970
                return t >= bounds.start && t < bounds.end
            }
            return .ok(filtered)

        case .arithmetic(let expression, let leftPath, let rightPath):
            guard let left = asNumber(pathGet(current, path: leftPath)),
                  let right = asNumber(pathGet(current, path: rightPath)) else {
                return .failed(code: "TRANSFORM_FAILED", message: "arithmetic needs numeric fields.")
            }
            switch expression {
            case .divide:
                guard right != 0 else {
                    return .failed(code: "TRANSFORM_FAILED", message: "Division by zero.")
                }
                return .ok(left / right)
            case .multiply: return .ok(left * right)
            case .add: return .ok(left + right)
            case .subtract: return .ok(left - right)
            }

        case .percentageChange(let fromPath, let toPath):
            guard let from = asNumber(pathGet(current, path: fromPath)),
                  let to = asNumber(pathGet(current, path: toPath)),
                  from != 0 else {
                return .failed(code: "TRANSFORM_FAILED", message: "percentageChange needs a non-zero base.")
            }
            return .ok(((to - from) / from) * 100)

        case .dateDifference(let fromPath, let toPath, _):
            guard let from = parseDate(pathGet(current, path: fromPath)),
                  let to = parseDate(pathGet(current, path: toPath)) else {
                return .failed(code: "TRANSFORM_FAILED", message: "dateDifference needs parseable dates.")
            }
            let days = Int(floor(to.timeIntervalSince(from) / 86_400))
            return .ok(days)

        case .unitConversion(_, _, let factor):
            guard let raw = asNumber(current) else {
                return .failed(code: "TRANSFORM_FAILED", message: "unitConversion needs a number.")
            }
            return .ok(raw * factor)
        }
    }

    private static func windowBounds(
        _ window: TransformOp.TimeWindow,
        timezone: String,
        clock: Date
    ) -> (start: TimeInterval, end: TimeInterval) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timezone) ?? .gmt
        let startOfDay = calendar.startOfDay(for: clock)
        switch window {
        case .today:
            let end = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? startOfDay.addingTimeInterval(86_400)
            return (startOfDay.timeIntervalSince1970, end.timeIntervalSince1970)
        case .yesterday:
            let start = calendar.date(byAdding: .day, value: -1, to: startOfDay) ?? startOfDay.addingTimeInterval(-86_400)
            return (start.timeIntervalSince1970, startOfDay.timeIntervalSince1970)
        case .thisWeek:
            let weekday = calendar.component(.weekday, from: startOfDay) // 1=Sun
            let daysFromSunday = weekday - 1
            let weekStart = calendar.date(byAdding: .day, value: -daysFromSunday, to: startOfDay)
                ?? startOfDay.addingTimeInterval(TimeInterval(-daysFromSunday) * 86_400)
            let end = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? startOfDay.addingTimeInterval(86_400)
            return (weekStart.timeIntervalSince1970, end.timeIntervalSince1970)
        }
    }

    static func pathGet(_ data: Any?, path: String) -> Any? {
        var cur: Any? = data
        for part in path.split(separator: ".").map(String.init) where !part.isEmpty {
            guard let dict = cur as? [String: Any] else { return nil }
            cur = dict[part]
        }
        return cur
    }

    private static func asNumber(_ value: Any?) -> Double? {
        switch value {
        case let n as Double: return n
        case let n as Int: return Double(n)
        case let n as Float: return Double(n)
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s)
        default: return nil
        }
    }

    private static func stringValue(_ value: Any?) -> String {
        switch value {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        case .none, is NSNull: return ""
        default: return String(describing: value!)
        }
    }

    private static func parseDate(_ value: Any?) -> Date? {
        if let date = value as? Date { return date }
        if let n = asNumber(value) {
            // Heuristic: seconds vs millis
            let interval = n > 1e12 ? n / 1000 : n
            return Date(timeIntervalSince1970: interval)
        }
        guard let text = value as? String, !text.isEmpty else { return nil }
        if let t = ISO8601DateFormatter().date(from: text) { return t }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd'T'HH:mm:ssXXXXX", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    private static func formatNumber(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(value))
            : String(value)
    }
}
