import VVSI
import AnyMetricsShared
import Foundation

enum FormStep: Hashable {
    case requestStep, valueStep, displayStep
}

enum HTTPMethodType: String, Equatable, CaseIterable {
    case POST, GET, HEAD, DELETE, PUT

    var hasBody: Bool {
        switch self {
        case .POST, .PUT, .DELETE:
            return true
        case .GET, .HEAD:
            return false
        }
    }
}

struct RefreshInterval: Hashable, Identifiable, Sendable {
    let interval: Int?
    var id: Int? { interval }

    static let bySystem = Self(from: nil)
    static let allCases = [nil, 900, 1800, 3600, 10800, 21600, 43200].map(Self.init(from:))

    init(from seconds: Int?) { interval = seconds }

    var choices: [Self] {
        Self.allCases.contains(self) ? Self.allCases : Self.allCases + [self]
    }

    var localizedString: String {
        typealias Field = AnyMetricsStrings.Addmetric.Field
        switch interval {
        case nil: return Field.refreshIntervalBySystem
        case 900: return Field.refreshInterval15min
        case 1800: return Field.refreshInterval30min
        case 3600: return Field.refreshInterval1h
        case 10800: return Field.refreshInterval3h
        case 21600: return Field.refreshInterval6h
        case 43200: return Field.refreshInterval12h
        case let seconds?: return Field.intervalSeconds(seconds)
        }
    }
}

extension MetricFormView {

    struct VState: StateProtocol {

        let id: UUID
        let isNew: Bool

        var title: String = ""
        var measure: String = ""
        var typeRule: ParseRules.RuleType = .none
        var parseConfigurationValue: String = ""
        var caseSensitive: Bool = false
        var original: Metric?
        var valueKind: MetricValueKind = .auto
        var fraction: Int?
        var evaluatedAt: Date?
        var comparisonOperand: String?
        var record: ParseRules.RecordMatch?
        var textPart: ParseRules.TextPart?
        var parseRules: String = "" {
            didSet {
                if oldValue != parseRules {
                    record = nil
                    textPart = nil
                }
            }
        }
        var result: String = ""
        var formatType: MetricFormatterType = .none
        var maxLengthValue: Int = DEFAULT_LENGTH_VALUE
        var resultWithError = false
        var isEdited: Bool { !isNew }
        var hasParseRuleError: Bool = false
        var parseErrorMessage: String = ""
        var widgetDesign: WidgetDesign = .roundedCard
        var widgetAppearance: WidgetAppearance = .roundedCard
        var imageDefaultApplied = false
        var created: Date = Date()
        var author: String?
        var description: String?
        var website: URL?
        var schemaVersion: Int = RuntimeCapabilities.current.schemaVersion
        var pipeline: TransformPipeline?

        var usesPipeline: Bool {
            guard let pipeline else { return false }
            return pipeline.schemaVersion >= 2 && !pipeline.transforms.isEmpty
        }

        var formatter: MetricValueFormatter {
            .init(format: formatType, length: maxLengthValue, fraction: fraction)
        }

        var rules: ParseRules {
            .init(parseRules: parseRules, type: typeRule, value: parseConfigurationValue,
                  caseSensitive: caseSensitive, record: record, textPart: textPart)
        }

        var titleIsEmpty: Bool { title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        func canAdvance(_ request: RequestFormView.VState) -> Bool {
            guard request.requestStatus == .success || request.requestStatus == .error,
                  !request.invalidHead else { return false }
            if request.resultKind == .image { return request.requestStatus == .error || request.responseImageData != nil }
            if request.checksStatus { return request.requestStatus == .error || request.httpStatusOK != nil }
            guard typeRule != .contains || !parseConfigurationValue.isEmpty else { return false }
            let hasPath = !parseRules.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            guard hasPath || request.isScalar || (usesPipeline && request.typeMetric != .web) else { return false }
            if request.requestStatus == .error { return true }
            return !hasParseRuleError && evaluatedAt == request.completedAt
        }

        mutating func setAppearance(_ appearance: WidgetAppearance) {
            widgetAppearance = appearance
            widgetDesign = appearance.matchingWidgetDesign ?? appearance.compatibleWidgetDesign(previous: widgetDesign)
            imageDefaultApplied = false
        }

        mutating func prepareAppearance(for kind: MetricResultKind) {
            if kind == .image, !widgetAppearance.isCustom {
                widgetAppearance.applyImageResultPresentation()
                imageDefaultApplied = true
            } else if kind == .content, imageDefaultApplied {
                widgetAppearance = .preset(widgetDesign)
                imageDefaultApplied = false
            }
        }
    }

    enum VAction: ActionProtocol {
        case syncResponse(RequestFormView.VState)
        case useManualPath
        case setTitle(String)
        case setMeasure(String)
        case setTypeRule(ParseRules.RuleType)
        case setParseConfigurationValue(String)
        case setCaseSensitive(Bool)
        case setParseRules(String)
        case setFormatType(MetricFormatterType)
        case setMaxLengthValue(Int)
        case setWidgetAppearance(WidgetAppearance)
        case applyBasis(Metric)
    }

    enum VNotification: NotificationProtocol {
        case error(String)
    }
}

extension Metric {

    static func canSave(from formState: MetricFormView.VState, requestState: RequestFormView.VState) -> Bool {
        guard !formState.titleIsEmpty else { return false }
        if requestState.requestStatus == .none, formState.original != nil { return true }
        return requestState.requestUrl.requestURL != nil && formState.canAdvance(requestState)
    }

    /// Suggested title from the request URL host (e.g. `api.example.com`).
    static func defaultTitle(from requestUrl: String) -> String? {
        guard var host = requestUrl.requestURL?.host else { return nil }
        host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return nil }
        if host.hasPrefix("www.") {
            return String(host.dropFirst(4))
        }
        return host
    }

    init?(
        formState: MetricFormView.VState,
        requestState: RequestFormView.VState,
        preview: MetricImagePreview? = nil
    ) {
        guard Self.canSave(from: formState, requestState: requestState) else { return nil }
        let title = formState.title.trimmingCharacters(in: .whitespacesAndNewlines)
        var appearance = formState.widgetAppearance
        if preview == nil {
            do {
                appearance = try appearance.preparingForFormSave(metricId: formState.id)
                // URL imports have already been loaded asynchronously in the editor.
                guard !appearance.containsURLImages else { return nil }
                if appearance.containsBase64Images {
                    try appearance.materializeImportedImages(metricId: formState.id)
                }
            } catch { return nil }
        }
        if requestState.requestStatus == .none, var original = formState.original {
            original.title = title
            original.measure = formState.measure
            original.widgetAppearance = appearance
            original.widgetDesign = formState.widgetDesign
            self = original
            return
        }

        guard let url = requestState.requestUrl.requestURL else { return nil }
        let request = RequestData(
            headers: requestState.httpHeaders,
            method: requestState.httpMethodType.rawValue,
            url: url,
            timeout: requestState.timeout,
            requestBody: requestState.httpMethodType.hasBody && !requestState.requestBody.isEmpty
                ? requestState.requestBody : nil
        )
        var savedRules = formState.rules
        if requestState.checksStatus || requestState.resultKind == .image {
            savedRules.record = nil
            savedRules.textPart = nil
        }
        self.init(
            id: formState.id, title: title, measure: formState.measure, type: requestState.typeMetric,
            resultKind: requestState.resultKind, valueKind: formState.valueKind,
            request: request, formatter: formState.formatter, rules: savedRules,
            schemaVersion: formState.schemaVersion, legacyCSV: requestState.typeMetric == .csv && requestState.legacyCSV,
            pipeline: formState.pipeline,
            created: formState.created, author: formState.author,
            description: formState.description, website: formState.website,
            interval: requestState.refreshInterval.interval,
            widgetDesign: formState.widgetDesign, widgetAppearance: appearance
        )
        guard requestState.requestStatus == .success else {
            if let original = formState.original, !MetricHistoryStore.shouldReset(existing: original, incoming: self) {
                result = original.result
                resultImagePath = original.resultImagePath
                resultWithError = original.resultWithError
                updated = original.updated
            }
            markRefreshFailed()
            return
        }
        updated = requestState.completedAt
        if requestState.resultKind == .image {
            if let preview {
                resultImagePath = preview.path
                return
            }
            guard let image = requestState.responseImageData,
                  let path = try? MetricResultImageStore.shared.save(data: image, metricId: formState.id)
            else { return nil }
            resultImagePath = path
        } else if requestState.checksStatus {
            guard let ok = requestState.httpStatusOK else { return nil }
            resultWithError = !ok
        } else {
            result = formState.result
            resultWithError = formState.resultWithError
        }
    }

    static func empty(id: UUID = .init()) -> Metric {
        .init(id: id, title: "", measure: "", type: .checkStatus)
    }
}
