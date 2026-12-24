import Foundation
import Combine
import AnyMetricsShared
import VVSI

let DEFAULT_LENGTH_VALUE = 0

extension MetricFormView {
    final class Interactor: ViewStateInteractorProtocol, InitialStateProtocol {
        typealias S = VState
        typealias A = VAction
        typealias N = VNotification

        let notifications: PassthroughSubject<N, Never> = .init()
        var initialState: VState

        let requestInteractor: RequestFormView.Interactor
        init(metric: Metric? = nil, requestInteractor: RequestFormView.Interactor) {
            self.requestInteractor = requestInteractor
            var state = VState(id: metric?.id ?? UUID(), isNew: metric == nil)
            if let metric {
                state.original = metric
                state.created = metric.created
                state.load(metric)
                state.result = metric.result
                state.resultWithError = metric.resultWithError
            }
            initialState = state
        }

        @MainActor
        func execute(_ state: @escaping CurrentState<S>, _ action: VAction, _ updater: @escaping StateUpdater<S>) {
            Task { @MainActor in
                await updater { form in
                    switch action {
                    case .setTitle(let text):
                        form.title = text
                        return
                    case .setMeasure(let text):
                        form.measure = text
                        return
                    case .setWidgetAppearance(let appearance):
                        form.setAppearance(appearance)
                        return
                    case .applyBasis(let metric):
                        form.load(metric)
                        return
                    case .setTypeRule(let type): form.typeRule = type
                    case .setParseConfigurationValue(let text): form.parseConfigurationValue = text
                    case .setCaseSensitive(let sensitive): form.caseSensitive = sensitive
                    case .setParseRules(let text): form.parseRules = text
                    case .setFormatType(let format): form.formatType = format
                    case .setMaxLengthValue(let length): form.maxLengthValue = length
                    case .useManualPath:
                        form.pipeline = nil
                        form.parseRules = ""
                    case .syncResponse(let request):
                        form.prepareAppearance(for: request.resultKind)
                        form.evaluatedAt = request.completedAt
                        if request.isScalar { form.parseRules = "" }
                        if request.checksStatus || request.resultKind == .image {
                            form.result = ""
                            form.resultWithError = request.httpStatusOK == false
                            return
                        }
                    }
                    form.evaluate(self.requestInteractor.document)
                }
            }
        }
    }
}

extension MetricFormView.VState {
    mutating func load(_ metric: Metric) {
        title = metric.title
        measure = metric.measure
        valueKind = metric.valueKind
        maxLengthValue = metric.formatter?.length ?? DEFAULT_LENGTH_VALUE
        fraction = metric.formatter?.fraction
        formatType = metric.formatter?.format ?? .none
        parseRules = metric.rules?.parseRules ?? ""
        record = metric.rules?.record
        textPart = metric.rules?.textPart
        typeRule = metric.rules?.type ?? .none
        parseConfigurationValue = metric.rules?.value ?? ""
        caseSensitive = metric.rules?.caseSensitive ?? false
        result = ""
        resultWithError = false
        evaluatedAt = nil
        hasParseRuleError = false
        parseErrorMessage = ""
        comparisonOperand = nil
        widgetDesign = metric.widgetDesign ?? .default
        widgetAppearance = metric.resolvedAppearance
        if widgetAppearance.matchingWidgetDesign == nil {
            widgetAppearance.presetId = WidgetAppearancePreset.custom.rawValue
        }
        imageDefaultApplied = false
        author = metric.author
        description = metric.description
        website = metric.website
        schemaVersion = metric.schemaVersion
        pipeline = metric.pipeline
    }

    mutating func evaluate(_ document: MetricResponseDocument?) {
        result = ""
        resultWithError = false
        comparisonOperand = nil
        hasParseRuleError = false
        parseErrorMessage = ""
        guard let document, usesPipeline || !parseRules.isEmpty || document.isScalar else { return }
        do {
            var extraction = rules
            extraction.type = .none
            let extracted = try document.evaluate(
                rules: extraction, formatter: formatter, pipeline: pipeline, validatePath: true
            )
            guard case .value(let value) = extracted else { return }
            if typeRule != .none { comparisonOperand = value }
            switch rules.parse(value) {
            case .value(let text): result = text
            case .status(let ok): resultWithError = !ok
            case .image: break
            }
        } catch {
            hasParseRuleError = true
            parseErrorMessage = error is MetricResponseDocument.EvaluationError || usesPipeline
                ? AnyMetricsStrings.Addmetric.Field.missingPath
                : ErrorMessageFormatter.parseRuleMessage(for: parseRules)
        }
    }
}

extension TypeMetric {
    var localizedString: String {
        switch self {
        case .json: return AnyMetricsStrings.Addmetric.Field.typeMetricJson
        case .web: return AnyMetricsStrings.Addmetric.Field.typeMetricWeb
        case .checkStatus: return AnyMetricsStrings.Addmetric.Field.typeMetricCheckstatus
        case .csv: return "CSV"
        case .rss: return "RSS"
        case .atom: return "Atom"
        case .xml: return "XML"
        }
    }
}

extension MetricResultKind {
    var localizedString: String {
        switch self {
        case .content: return AnyMetricsStrings.Addmetric.Field.resultTypeContent
        case .image: return AnyMetricsStrings.Addmetric.Field.resultTypeImage
        }
    }
}

extension MetricFormatterType {
    var localizedName: String {
        switch self {
        case .none: return AnyMetricsStrings.Addmetric.Field.valueTypeNone
        case .currency: return AnyMetricsStrings.Addmetric.Field.valueTypeCurrency
        }
    }
}

extension ParseRules.RuleType {
    var localizedName: String {
        switch self {
        case .none: return AnyMetricsStrings.Addmetric.Field.ruleTypeNone
        case .equal: return AnyMetricsStrings.Addmetric.Field.ruleTypeEqual
        case .contains: return AnyMetricsStrings.Addmetric.Field.ruleTypeContains
        }
    }
}
