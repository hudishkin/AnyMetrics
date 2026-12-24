import Foundation

/// Client capability profile sent with generate so the server does not emit
/// recipes the installed app cannot refresh (Package F).
public struct RuntimeCapabilities: Hashable, Sendable, Codable, Equatable {
    public var schemaVersion: Int
    public var metricTypes: [String]
    public var resultKinds: [String]
    public var methods: [String]
    public var transforms: [String]
    public var formats: [String]
    public var csvFeatures: [String]?
    public var parserFeatures: [String]?
    public var dynamicDateParams: Bool
    public var unitConversion: Bool
    public var maxTransformSteps: Int

    public init(
        schemaVersion: Int,
        metricTypes: [String],
        resultKinds: [String],
        methods: [String],
        transforms: [String],
        formats: [String],
        dynamicDateParams: Bool,
        unitConversion: Bool,
        maxTransformSteps: Int,
        csvFeatures: [String]? = nil,
        parserFeatures: [String]? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.metricTypes = metricTypes
        self.resultKinds = resultKinds
        self.methods = methods
        self.transforms = transforms
        self.formats = formats
        self.dynamicDateParams = dynamicDateParams
        self.unitConversion = unitConversion
        self.maxTransformSteps = maxTransformSteps
        self.csvFeatures = csvFeatures
        self.parserFeatures = parserFeatures
    }

    /// Capabilities of this app build.
    public static let current = RuntimeCapabilities(
        schemaVersion: 2,
        metricTypes: ["json", "web", "checkStatus", "csv", "rss", "atom", "xml"],
        resultKinds: ["content", "image"],
        methods: ["GET", "HEAD", "POST"],
        transforms: [
            "filterTime", "count", "sort", "latest",
            "sum", "avg", "min", "max",
            "arithmetic", "percentageChange", "dateDifference", "unitConversion",
        ],
        formats: ["json", "html", "rss", "atom", "xml", "csv"],
        dynamicDateParams: true,
        unitConversion: true,
        maxTransformSteps: TransformPipelineEvaluator.maxSteps,
        csvFeatures: ["semicolon", "tab", "multiline", "preamble"],
        parserFeatures: ["record", "textPart"]
    )
}
