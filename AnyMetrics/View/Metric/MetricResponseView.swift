import SwiftUI
import AnyMetricsShared
import VVSI

fileprivate enum Constants {
    static let imageRefresh = Image(systemName: "arrow.clockwise")
    static let zero: CGFloat = 0
    static let lengthLabelInset = EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)
    static let lengthLabelBackground = AnyMetricsAsset.Assets.secondaryText.swiftUIColor.opacity(0.5)
    static let lengthLabelCorner: CGFloat = 20
    static let infinityChar = "∞"
    static let smallFont = Font.system(size: 12, weight: .regular, design: .default)
    static let mainButtonFont = Font.system(size: 17, weight: .semibold, design: .default)
    static let requestImage = Image(systemName: "paperplane")
    static let createNewIcon: CGFloat = 16
    static let buttonBackground = AnyMetricsAsset.Assets.baseText.swiftUIColor
    static let requestButtonInset = EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16)
    static let requestButtonCorner: CGFloat = 24
    static let borderWidth: CGFloat = 1
    static let codeBottomPadding: CGFloat = -10
}

struct MetricResponseView: View {

    @Binding
    var allowDismissed: Bool
    @State
    var showNext = false
    @State
    private var dismissLockWorkItem: DispatchWorkItem?

    @EnvironmentObject
    var viewState: ViewState<MetricFormView.Interactor>
    @EnvironmentObject
    var requestViewState: ViewState<RequestFormView.Interactor>
    @Environment(\.metricFormSession)
    private var formSession
    var action: (Metric) -> Void

    private var typeCode: CodeView.CodeType {
        switch requestViewState.state.typeMetric {
        case .web:
            return .html
        case .json, .checkStatus, .csv, .rss, .atom, .xml:
            return .json
        }
    }

    var body: some View {
        GeometryReader { geometry in
            VStack {
                VStack(alignment: .center) {
                    if requestViewState.state.requestStatus == .loading {
                        ProgressView()
                    } else if requestViewState.state.response.isEmpty {
                        VStack {
                            Button {
                                self.requestViewState.trigger(.makeRequest)
                            } label: {
                                HStack {
                                    Constants.requestImage
                                        .font(.system(size: Constants.createNewIcon, weight: .thin))
                                        .foregroundColor(Constants.buttonBackground)
                                    Text(AnyMetricsStrings.Addmetric.Button.makeRequest)
                                        .font(Constants.mainButtonFont)
                                        .foregroundColor(Constants.buttonBackground)
                                }
                                .padding(Constants.requestButtonInset)
                                .overlay(RoundedRectangle(cornerRadius: Constants.requestButtonCorner)
                                    .stroke(Constants.buttonBackground, lineWidth: Constants.borderWidth))
                            }
                        }
                        .frame(
                                minWidth: 0,
                                maxWidth: .infinity,
                                minHeight: 0,
                                maxHeight: .infinity)

                    } else {
                        CodeView(
                            code: Binding(
                                get: { requestViewState.state.response },
                                set: { _ in }
                            ),
                            codeType: .constant(self.typeCode),
                            onSelectParseRule: viewState.state.usesPipeline || requestViewState.state.isScalar
                                ? nil
                                : { parseRule in
                                    viewState.trigger(.setParseRules(parseRule))
                                }
                        )
                        .padding(.bottom, Constants.codeBottomPadding)
                        .frame(
                                minWidth: 0,
                                maxWidth: .infinity,
                                minHeight: 0,
                                maxHeight: .infinity)
                    }
                }
                .background(requestViewState.state.response.isEmpty ? .clear : Color(uiColor: .systemBackground))
                .frame(
                    width: geometry.size.width,
                    height: geometry.size.height / 2.5,
                    alignment: .center)
                 .background(Color(uiColor: .systemGroupedBackground))


                // MARK: - Form
                Form {
                    Section {
                        if requestViewState.state.requestStatus == .error {
                            Text(requestViewState.state.errorMessage).foregroundColor(.red)
                            Text(AnyMetricsStrings.Addmetric.Field.unverified).font(.caption)
                        }
                        if let pipeline = viewState.state.pipeline, viewState.state.usesPipeline,
                           requestViewState.state.typeMetric != .web {
                            DisclosureGroup(AnyMetricsStrings.Addmetric.Field.pipeline) {
                                Text(pipelineDescription(pipeline))
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                            }
                            Button(AnyMetricsStrings.Addmetric.Field.manualPath) {
                                viewState.trigger(.useManualPath)
                            }
                        } else if requestViewState.state.isScalar {
                            Text(AnyMetricsStrings.Addmetric.Field.scalar)
                        } else {
                            TextField(
                                getRulesPlaceholder(),
                                text: formBinding(for: \.parseRules, set: MetricFormView.VAction.setParseRules))
                                .textInputAutocapitalization(.never)
                                .disableAutocorrection(true)
                        }

                        if viewState.state.hasParseRuleError {
                            Text(viewState.state.parseErrorMessage)
                                .font(.caption)
                                .foregroundColor(AnyMetricsAsset.Assets.red.swiftUIColor)
                        }

                        Picker(
                            AnyMetricsStrings.Addmetric.Field.typeParseRuleTitle,
                            selection: formBinding(for: \.typeRule, set: MetricFormView.VAction.setTypeRule)) {
                                ForEach(ParseRules.RuleType.allCases, id: \.self) { item in
                                    Text(item.localizedName).tag(item)
                                }
                        }
                        .pickerStyle(.automatic)
                        if viewState.state.typeRule != .none {
                            HStack(alignment: .center, spacing: Constants.zero) {
                                TextField(AnyMetricsStrings.Addmetric.Field.ruleTypePlaceholder,
                                    text: formBinding(for: \.parseConfigurationValue, set: MetricFormView.VAction.setParseConfigurationValue))
                                .disableAutocorrection(true)
                            }

                            if let operand = viewState.state.comparisonOperand {
                                LabeledContent(AnyMetricsStrings.Addmetric.Field.comparisonOperand, value: operand)
                            }
                            HStack(alignment: .center, spacing: Constants.zero) {
                                Toggle(AnyMetricsStrings.Addmetric.Field.caseSensitive, isOn: formBinding(for: \.caseSensitive, set: MetricFormView.VAction.setCaseSensitive))
                            }
                        }

                    }
                    footer: {
                        if viewState.state.typeRule == .contains {
                            VStack {
                                Text(AnyMetricsStrings.Addmetric.Field.ruleTypeContainsDescription)
                            }
                        } else if viewState.state.typeRule == .equal {
                            VStack {
                                Text(AnyMetricsStrings.Addmetric.Field.ruleTypeEqualDescription)
                            }
                        }
                    }

                    if requestViewState.state.canSetupResponse && enableNextButton() {
                        Section {
                            HStack(alignment: .top) {
                                Text(AnyMetricsStrings.Addmetric.Field.value)
                                Spacer()
                                Text(getResultText())
                                    .foregroundColor(AnyMetricsAsset.Assets.secondaryText.swiftUIColor)
                                    .multilineTextAlignment(.trailing)
                                    .textSelection(.enabled)
                            }

                        } header: {
                            Text(AnyMetricsStrings.Addmetric.Section.result)
                        }
                    }

                    Group {
                        Section {
                            Picker(
                                AnyMetricsStrings.Addmetric.Field.valueType,
                                selection: formBinding(for: \.formatType, set: MetricFormView.VAction.setFormatType)) {
                                ForEach(MetricFormatterType.allCases, id: \.self) { item in
                                    Text(item.localizedName).tag(item)
                                }
                            }
                            .pickerStyle(.automatic)

                            if viewState.state.formatType == .none {
                                HStack(alignment: .center, spacing: 0) {
                                    Stepper(value: formBinding(for: \.maxLengthValue, set: MetricFormView.VAction.setMaxLengthValue), in: 0...Int.max) {
                                        HStack {
                                            Text(AnyMetricsStrings.Addmetric.Field.maxLength)
                                            Spacer()
                                            Text(maxLength())
                                                .font(Constants.smallFont)
                                                .padding(Constants.lengthLabelInset)
                                                .foregroundColor(AnyMetricsAsset.Assets.baseText.swiftUIColor)
                                                .background(Constants.lengthLabelBackground)
                                                .cornerRadius(Constants.lengthLabelCorner)
                                        }
                                    }
                                }
                            }
                        } header: {
                            Text(AnyMetricsStrings.Addmetric.Section.formatSettings)
                        }
                    }

                }
            }
            .navigationDestination(isPresented: $showNext) {
                MetricFormView.DisplayView(allowDismissed: $allowDismissed, action: action)
                    .environmentObject(viewState)
                    .environmentObject(requestViewState)
            }
            .safeAreaInset(edge: .bottom) {
                PrimaryActionButton(
                    title: AnyMetricsStrings.Addmetric.Button.next,
                    isEnabled: enableNextButton(),
                    accessibilityIdentifier: "metric.form.value.next"
                ) {
                    showNext = true
                    formSession.advance(to: AnalyticsEvents.FormStep.display)
                }
                .padding()
                .background(Color(uiColor: .systemGroupedBackground))
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(AnyMetricsStrings.Addmetric.titleValue)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if requestViewState.state.requestStatus == .loading {
                        ProgressView()
                    } else {
                        Button {
                            requestViewState.trigger(.makeRequest)
                        } label: {
                            Constants.imageRefresh
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Link(AnyMetricsStrings.Common.faq, destination: AppConfig.Urls.rules)
                }
            }
            .tint(AnyMetricsAsset.Assets.baseText.swiftUIColor)
            .onChange(of: requestViewState.state.completedAt) { _ in
                viewState.trigger(.syncResponse(requestViewState.state))
            }
            .onAppear {
                viewState.trigger(.syncResponse(requestViewState.state))
                dismissLockWorkItem?.cancel()
                let work = DispatchWorkItem {
                    allowDismissed = false
                }
                dismissLockWorkItem = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
            }
            .onDisappear {
                dismissLockWorkItem?.cancel()
                dismissLockWorkItem = nil
            }
        }
    }

    private func pipelineDescription(_ pipeline: TransformPipeline) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(pipeline) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    func getRulesPlaceholder() -> String {
        switch requestViewState.state.typeMetric {
        case .json, .checkStatus:
            return AnyMetricsStrings.Addmetric.Field.jsonParseRulePlaceholder
        case .web:
            return AnyMetricsStrings.Addmetric.Field.htmlParseRulePlaceholder
        case .csv:
            return AnyMetricsStrings.Addmetric.Field.csvParseRulePlaceholder
        case .xml:
            return AnyMetricsStrings.Addmetric.Field.xmlParseRulePlaceholder
        case .rss, .atom:
            return AnyMetricsStrings.Addmetric.Field.feedParseRulePlaceholder
        }
    }

    func getResultText() -> String {
        if viewState.state.typeRule != .none {
            return String(!viewState.state.resultWithError)
        }
        return viewState.state.result.isEmpty ? "-" : viewState.state.result
    }

    func maxLength() -> String {
        if viewState.state.maxLengthValue == 0 {
            return Constants.infinityChar
        } else {
            return String(viewState.state.maxLengthValue)
        }
    }

    func enableNextButton() -> Bool {
        viewState.state.canAdvance(requestViewState.state)
    }

    private func formBinding<Value>(
        for keyPath: KeyPath<MetricFormView.VState, Value>,
        set action: @escaping (Value) -> MetricFormView.VAction
    ) -> Binding<Value> {
        Binding(
            get: { viewState.state[keyPath: keyPath] },
            set: { viewState.trigger(action($0)) }
        )
    }
}


#if DEBUG
struct MetricResponseView_Previews: PreviewProvider {
    static var previews: some View {
        let requestInteractor = RequestFormView.Interactor()
        NavigationStack {
            MetricResponseView(allowDismissed: .constant(false), action: { _ in

            })
            .environmentObject(ViewState(MetricFormView.Interactor(requestInteractor: requestInteractor)))
            .environmentObject(ViewState(requestInteractor))
            .preferredColorScheme(.light)
        }
    }
}
#endif
