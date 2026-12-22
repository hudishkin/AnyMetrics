import SwiftUI
import UIKit
import VVSI
import AnyMetricsShared

struct RequestFormView: View {

    @EnvironmentObject
    var viewState: ViewState<RequestFormView.Interactor>

    var screenTitle: String = AnyMetricsStrings.Addmetric.titleRequest
    var currentMetricID: UUID?
    var onApplyBasis: (Metric) -> Void = { _ in }

    @State
    private var activeSheet: HeaderSheet?
    @State
    private var showBasisPicker = false

    var body: some View {
        Form {
            Section {
                TextField(
                    AnyMetricsStrings.Addmetric.Field.urlPlaceholder,
                    text: binding(for: \.requestUrl, set: VAction.setRequestUrl))
                .disableAutocorrection(true)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .accessibilityIdentifier("metric.form.url")
                Picker(
                    AnyMetricsStrings.Addmetric.Field.httpMethod,
                    selection: binding(for: \.httpMethodType, set: VAction.setHTTPMethodType)) {
                        ForEach(HTTPMethodType.allCases, id: \.self) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.automatic)

                Picker(
                    AnyMetricsStrings.Addmetric.Field.resultType,
                    selection: binding(for: \.resultKind, set: VAction.setResultKind)) {
                        ForEach(MetricResultKind.allCases, id: \.self) { item in
                            Text(item.localizedString).tag(item)
                        }
                    }
                    .pickerStyle(.automatic)

                if viewState.state.resultKind == .content {
                    Picker(
                        AnyMetricsStrings.Addmetric.Field.typeMetric,
                        selection: binding(for: \.typeMetric, set: VAction.setTypeMetric)) {
                            ForEach(TypeMetric.allCases, id: \.self) { item in
                                Text(item.localizedString).tag(item)
                            }
                        }
                        .pickerStyle(.automatic)
                }

                Picker(
                    AnyMetricsStrings.Addmetric.Field.refreshInterval,
                    selection: binding(for: \.refreshInterval, set: VAction.setRefreshInterval)) {
                        ForEach(viewState.state.refreshInterval.choices) { item in
                            Text(item.localizedString).tag(item)
                        }
                    }
                    .pickerStyle(.automatic)

            } header: {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        sectionTitle
                        Spacer()
                        basisButton
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 6) {
                        sectionTitle
                        basisButton
                    }
                }
            } footer: {
                if viewState.state.invalidHead {
                    Text(AnyMetricsStrings.Addmetric.Field.headInfo).foregroundColor(.red)
                } else if viewState.state.httpMethodType.hasBody {
                    Text(AnyMetricsStrings.Addmetric.Field.requestWarning)
                }
            }
            if viewState.state.httpMethodType.hasBody {
                Section {
                    TextEditor(text: binding(for: \.requestBody, set: VAction.setRequestBody))
                        .textInputAutocapitalization(.never)
                        .frame(minHeight: Constants.requestBodyMinHeight)
                        .font(Constants.responseFont)
                        .disableAutocorrection(true)
                } header: {
                    Text(AnyMetricsStrings.Addmetric.Field.requestBody)
                }
            }
            Section {
                ForEach(viewState.state.httpHeaders.sorted(by: >), id: \.key) { item in
                    Button {
                        activeSheet = .edit(key: item.key, value: item.value)
                    } label: {
                        HStack(alignment: .center, spacing: Constants.zero) {
                            Text(item.key)
                                .foregroundColor(AnyMetricsAsset.Assets.baseText.swiftUIColor)
                            Spacer()
                            Text(item.value)
                                .foregroundColor(AnyMetricsAsset.Assets.secondaryText.swiftUIColor)
                        }
                    }
                }
                HStack(alignment: .center) {
                    Button {
                        activeSheet = .add
                    } label: {
                        HStack {
                            Image(systemName: "plus")
                                .font(.system(size: Constants.createNewIcon, weight: .thin))
                                .foregroundColor(AnyMetricsAsset.Assets.baseText.swiftUIColor)
                                .frame(width: Constants.createNewIcon, height: Constants.createNewIcon)
                            Text(AnyMetricsStrings.Addmetric.Button.addHttpHeader)
                                .font(Constants.mainButtonFont)
                                .foregroundColor(AnyMetricsAsset.Assets.baseText.swiftUIColor)
                        }
                    }
                }
            } header: {
                Text(AnyMetricsStrings.Addmetric.Section.httpHeaders)
            }

            if showsRequestResult {
                Section {
                    if case .error = viewState.state.requestStatus {
                        Text(viewState.state.errorMessage.isEmpty
                             ? AnyMetricsStrings.Common.error
                             : viewState.state.errorMessage)
                            .foregroundColor(AnyMetricsAsset.Assets.red.swiftUIColor)
                            .font(.caption)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } footer: {
                    requestResultFooter
                }
            }
        }
        .disabled(viewState.state.requestStatus == .loading)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(screenTitle)
        .accessibilityIdentifier("metric.form.request")
        .sheet(isPresented: $showBasisPicker) {
            MetricBasisPickerView(excludingID: currentMetricID) { metric in
                showBasisPicker = false
                onApplyBasis(metric)
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .add:
                AddHeaderView(mode: .add, existing: viewState.state.httpHeaders) { headerName, headerValue in
                    viewState.trigger(.addHeader(name: headerName, value: headerValue))
                }
            case .edit(let key, let value):
                AddHeaderView(
                    mode: .edit,
                    existing: viewState.state.httpHeaders,
                    headerName: key,
                    headerValue: value,
                    onDelete: {
                        viewState.trigger(.removeHeader(name: key))
                    }
                ) { newName, newValue in
                    viewState.trigger(.editHeader(
                        oldName: key,
                        newName: newName,
                        newValue: newValue
                    ))
                }
            }
        }
    }

    private var sectionTitle: some View {
        Text(AnyMetricsStrings.Addmetric.Section.requestSettings)
    }

    private var basisButton: some View {
        Button {
            showBasisPicker = true
        } label: {
            HStack(spacing: 6) {
                Text(AnyMetricsStrings.Addmetric.Basis.button)
                Constants.imageArrow
            }
            .foregroundColor(AnyMetricsAsset.Assets.baseText.swiftUIColor)
        }
        .buttonStyle(.borderless)
    }

    private var showsRequestResult: Bool {
        if case .error = viewState.state.requestStatus { return true }
        return !viewState.state.response.isEmpty || viewState.state.responseImageData != nil
    }

    @ViewBuilder
    private var requestResultFooter: some View {
        if viewState.state.resultKind == .image {
            if let data = viewState.state.responseImageData,
               let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: Constants.imagePreviewMaxHeight)
                    .clipShape(RoundedRectangle(cornerRadius: Constants.imagePreviewCorner, style: .continuous))
            }
        } else if !viewState.state.response.isEmpty {
            Text(viewState.state.response)
                .font(Constants.responseFont)
                .foregroundColor(AnyMetricsAsset.Assets.secondaryText.swiftUIColor)
                .frame(maxHeight: Constants.responseMaxHeight)
                .overlay(
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(uiColor: .systemGroupedBackground).opacity(0),
                                    Color(uiColor: .systemGroupedBackground)
                                ],
                                startPoint: UnitPoint.top,
                                endPoint: UnitPoint.bottom
                            )
                        )
                )
        }
    }

    private func binding<Value: Equatable>(
        for keyPath: KeyPath<VState, Value>,
        set action: @escaping (Value) -> VAction
    ) -> Binding<Value> {
        Binding(
            get: { viewState.state[keyPath: keyPath] },
            set: { value in
                // Resigning first responder may submit the same text again during a request.
                guard value != viewState.state[keyPath: keyPath] else { return }
                viewState.trigger(action(value))
            }
        )
    }
}

extension RequestFormView {
    enum HeaderSheet: Identifiable {
        case add
        case edit(key: String, value: String)

        var id: String {
            switch self {
            case .add: return "add"
            case .edit(let key, _): return "edit-\(key)"
            }
        }
    }
}

private extension RequestFormView {
    enum Constants {
        static let imageArrow = Image(systemName: "arrow.right")
        static let responseFont = Font.system(size: 12, design: .monospaced)
        static let zero: CGFloat = 0
        static let mainButtonFont = Font.body.weight(.semibold)
        static let createNewIcon: CGFloat = 16
        static let requestBodyMinHeight: CGFloat = 100
        static let responseMaxHeight: CGFloat = 300
        static let imagePreviewMaxHeight: CGFloat = 220
        static let imagePreviewCorner: CGFloat = 12
    }
}
