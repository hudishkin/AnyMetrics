import Foundation
import Combine
import SwiftyJSON
import SwiftSoup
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
        private var disposables = Set<AnyCancellable>()

        init(metric: Metric? = nil, requestInteractor: RequestFormView.Interactor) {
            self.requestInteractor = requestInteractor

            if let metric {
                var state = VState(id: metric.id, isNew: false)
                state.title = metric.title
                state.measure = metric.measure
                state.maxLengthValue = metric.formatter?.length ?? DEFAULT_LENGTH_VALUE
                state.parseRules = metric.rules?.parseRules ?? ""
                state.typeRule = metric.rules?.type ?? .none
                state.formatType = metric.formatter?.format ?? .none
                state.parseConfigurationValue = metric.rules?.value ?? ""
                state.caseSensitive = metric.rules?.caseSensitive ?? false
                state.result = metric.result
                state.resultWithError = metric.resultWithError
                state.isEdited = true
                state.widgetDesign = metric.widgetDesign ?? .default
                state.widgetAppearance = metric.widgetAppearance ?? .preset(metric.widgetDesign ?? .default)
                if state.widgetAppearance.isCustom || state.widgetAppearance.matchingWidgetDesign == nil {
                    var custom = state.widgetAppearance
                    custom.presetId = WidgetAppearancePreset.custom.rawValue
                    state.widgetAppearance = custom
                    state.savedCustomAppearance = custom
                }
                state.created = metric.created
                state.author = metric.author
                state.description = metric.description
                state.website = metric.website
                state.schemaVersion = metric.schemaVersion
                state.pipeline = metric.pipeline
                self.initialState = state
            } else {
                let state = VState(id: UUID(), isNew: true)
                self.initialState = state
            }
        }

        @MainActor
        func execute(
            _ state: @escaping CurrentState<S>,
            _ action: VAction,
            _ updater: @escaping StateUpdater<S>
        ) {
            switch action {
            case .updateValue(let rule, let length):
                Task { @MainActor in
                    await updateValue(state: state, updater: updater, rule: rule, length: length)
                }
            case .setTitle(let value):
                Task { @MainActor in
                    await updater { $0.title = value }
                }
            case .setMeasure(let value):
                Task { @MainActor in
                    await updater { $0.measure = value }
                }
            case .setTypeRule(let value):
                Task { @MainActor in
                    await updater { $0.typeRule = value }
                    await self.updateValue(state: state, updater: updater)
                }
            case .setParseConfigurationValue(let value):
                Task { @MainActor in
                    await updater { $0.parseConfigurationValue = value }
                    await self.updateValue(state: state, updater: updater)
                }
            case .setCaseSensitive(let value):
                Task { @MainActor in
                    await updater { $0.caseSensitive = value }
                    await self.updateValue(state: state, updater: updater)
                }
            case .setParamEqualTo(let value):
                Task { @MainActor in
                    await updater { $0.paramEqualTo = value }
                }
            case .setParseRules(let value):
                Task { @MainActor in
                    await updater { $0.parseRules = value }
                    await self.updateValue(state: state, updater: updater, rule: value)
                }
            case .setFormatType(let value):
                Task { @MainActor in
                    await updater { $0.formatType = value }
                    await self.updateValue(state: state, updater: updater)
                }
            case .setMaxLengthValue(let value):
                Task { @MainActor in
                    await updater { $0.maxLengthValue = value }
                    await self.updateValue(state: state, updater: updater, length: value)
                }
            case .setWidgetAppearance(let value):
                Task { @MainActor in
                    await updater {
                        var appearance = value
                        if appearance.isCustom || appearance.matchingWidgetDesign == nil {
                            appearance.presetId = WidgetAppearancePreset.custom.rawValue
                            $0.savedCustomAppearance = appearance
                        }
                        if let matched = appearance.matchingWidgetDesign {
                            $0.widgetDesign = matched
                        } else {
                            $0.widgetDesign = appearance.compatibleWidgetDesign(previous: $0.widgetDesign)
                        }
                        $0.widgetAppearance = appearance
                    }
                }
            case .applyBasis(let metric):
                Task { @MainActor in
                    await updater { state in
                        state.title = metric.title
                        state.measure = metric.measure
                        state.maxLengthValue = metric.formatter?.length ?? DEFAULT_LENGTH_VALUE
                        state.parseRules = metric.rules?.parseRules ?? ""
                        state.typeRule = metric.rules?.type ?? .none
                        state.formatType = metric.formatter?.format ?? .none
                        state.parseConfigurationValue = metric.rules?.value ?? ""
                        state.caseSensitive = metric.rules?.caseSensitive ?? false
                        state.result = metric.result
                        state.resultWithError = metric.resultWithError
                        state.hasParseRuleError = false
                        state.parseErrorMessage = ""
                        state.author = metric.author
                        state.description = metric.description
                        state.website = metric.website
                        state.schemaVersion = metric.schemaVersion
                        state.pipeline = metric.pipeline
                        state.widgetDesign = metric.widgetDesign ?? .default
                        state.widgetAppearance = metric.copyingWidgetFiles(to: state.id)
                            ?? .preset(metric.widgetDesign ?? .default)
                        state.savedCustomAppearance = nil
                        if state.widgetAppearance.isCustom || state.widgetAppearance.matchingWidgetDesign == nil {
                            var custom = state.widgetAppearance
                            custom.presetId = WidgetAppearancePreset.custom.rawValue
                            state.widgetAppearance = custom
                            state.savedCustomAppearance = custom
                        }
                    }
                }
            }
        }

        @MainActor
        private func updateValue(
            state: @escaping CurrentState<S>,
            updater: @escaping StateUpdater<S>,
            rule: String? = nil,
            length: Int? = nil
        ) async {
            guard let currentState = await state() else { return }

            let rules = rule ?? currentState.parseRules
            let formatter = MetricValueFormatter(
                format: currentState.formatType,
                length: length ?? currentState.maxLengthValue
            )

            await updater {
                if let value = self.requestInteractor.parserDocument?.parseValue(by: rules, formatter: formatter) {
                    if currentState.typeRule != .none {
                        let parseRule = ParseRules(
                            parseRules: rules,
                            type: currentState.typeRule,
                            value: currentState.parseConfigurationValue,
                            caseSensitive: currentState.caseSensitive
                        )
                        switch parseRule.parse(value) {
                        case .status(let status):
                            $0.resultWithError = !status
                            $0.result = String(describing: status)
                        case .value(let parsedValue):
                            $0.result = parsedValue
                        case .image:
                            break
                        }
                        $0.hasParseRuleError = false
                        $0.parseErrorMessage = ""
                    } else {
                        $0.result = value
                        $0.hasParseRuleError = false
                        $0.parseErrorMessage = ""
                    }
                } else {
                    $0.hasParseRuleError = true
                    $0.parseErrorMessage = ErrorMessageFormatter.parseRuleMessage(for: rules)
                }
            }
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
