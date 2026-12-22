import SwiftUI
import UniformTypeIdentifiers
import VVSI
import AnyMetricsShared

/// A preview must never overwrite the live result (even when both use the same format).
final class MetricImagePreview: ObservableObject {
    private let id = UUID()
    private let store: MetricResultImageStore
    @Published private(set) var path: String?

    init(store: MetricResultImageStore = .shared) {
        self.store = store
    }

    func update(_ data: Data?) {
        let next = data.flatMap { try? store.save(data: $0, metricId: id) }
        if next == nil, let path { store.delete(relativePath: path) }
        path = next
    }

    deinit {
        if let path { store.delete(relativePath: path) }
    }
}

extension MetricFormView {

    struct DisplayView: View {

        @Binding
        var allowDismissed: Bool
        @State
        private var showSaveError = false
        @State
        private var showStyleEditor = false
        @State
        private var showStyleImporter = false
        @State
        private var styleImportError: String?
        @State
        private var editorDraft: WidgetAppearance = .preset(.default)
        @Environment(\.dynamicTypeSize) private var dynamicTypeSize
        @StateObject private var preview = MetricImagePreview()
        @State private var importTask: Task<Void, Never>?
        @State private var loadingBackground = false
        @State
        private var dismissLockWorkItem: DispatchWorkItem?
        @EnvironmentObject
        var viewState: ViewState<MetricFormView.Interactor>
        @EnvironmentObject
        var requestViewState: ViewState<RequestFormView.Interactor>
        var action: (Metric) -> Void
        var screenTitle: String = AnyMetricsStrings.Addmetric.titleDisplay

        var body: some View {
            Form {
                Section {
                    VStack(spacing: 12) {
                        selectedDesignPreview
                        if importTask != nil {
                            ProgressView(AnyMetricsStrings.Addmetric.Design.styleLoading)
                        } else {
                            designActionsMenu
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                }

                Section {
                    labelField(
                        AnyMetricsStrings.Addmetric.Field.title,
                        placeholder: AnyMetricsStrings.Addmetric.Field.titlePlaceholder,
                        text: formBinding(for: \.title, set: MetricFormView.VAction.setTitle)
                    )
                    labelField(
                        AnyMetricsStrings.Addmetric.Field.paramMeasure,
                        placeholder: AnyMetricsStrings.Addmetric.Field.paramMeasurePlaceholder,
                        text: formBinding(for: \.measure, set: MetricFormView.VAction.setMeasure)
                    )
                    .disabled(!isShownInDesign(.measure))
                } header: {
                    Text(AnyMetricsStrings.Addmetric.Field.labels)
                } footer: {
                    if viewState.state.titleIsEmpty {
                        Text(AnyMetricsStrings.Addmetric.Field.requiredTitle)
                    } else {
                        Text(AnyMetricsStrings.Addmetric.Field.labelsFooter)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                PrimaryActionButton(
                    title: viewState.state.isEdited
                        ? AnyMetricsStrings.Addmetric.Button.save
                        : AnyMetricsStrings.Addmetric.Button.add,
                    isEnabled: importTask == nil && enableNextButton(),
                    accessibilityIdentifier: viewState.state.isEdited
                        ? "metric.form.save"
                        : "metric.form.add"
                ) {
                    guard let metric = Metric(
                        formState: viewState.state,
                        requestState: requestViewState.state
                    ) else {
                        showSaveError = true
                        return
                    }
                    action(metric)
                }
                .padding()
                .background(Color(uiColor: .systemGroupedBackground))
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(screenTitle)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("metric.form.display")
            .alert(AnyMetricsStrings.Common.error, isPresented: $showSaveError) {
                Button(AnyMetricsStrings.Common.ok, role: .cancel) {}
            } message: {
                Text(AnyMetricsStrings.Addmetric.Error.cannotSave)
            }
            .alert(
                AnyMetricsStrings.Common.error,
                isPresented: Binding(
                    get: { styleImportError != nil },
                    set: { if !$0 { styleImportError = nil } }
                )
            ) {
                Button(AnyMetricsStrings.Common.ok, role: .cancel) {}
            } message: {
                Text(styleImportError ?? "")
            }
            .sheet(isPresented: $showStyleEditor) {
                styleEditorSheet
            }
            .fileImporter(
                isPresented: $showStyleImporter,
                allowedContentTypes: [.json, .plainText],
                allowsMultipleSelection: false
            ) { result in
                handleStyleImport(result)
            }
            .onAppear {
                applyDefaultTitleIfNeeded()
                refreshPreviewImagePath()
                scheduleDismissLock()
            }
            .onDisappear {
                importTask?.cancel()
                importTask = nil
                dismissLockWorkItem?.cancel()
                dismissLockWorkItem = nil
            }
            .onChange(of: requestViewState.state.responseImageData) { _ in
                refreshPreviewImagePath()
            }
        }

        private func labelField(_ label: String, placeholder: String, text: Binding<String>) -> some View {
            let stacked = dynamicTypeSize.isAccessibilitySize
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            return layout {
                Text(label)
                TextField(placeholder, text: text)
                    .multilineTextAlignment(stacked ? .leading : .trailing)
            }
        }

        private var styleEditorSheet: some View {
            NavigationView {
                WidgetDesignEditorView(
                    appearance: $editorDraft,
                    metric: previewMetric(appearance: editorDraft),
                    loadingBackground: $loadingBackground
                )
                .navigationTitle(AnyMetricsStrings.Addmetric.Design.editStyle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(AnyMetricsStrings.Common.close) {
                            showStyleEditor = false
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(AnyMetricsStrings.Common.save) {
                            if editorDraft != viewState.state.widgetAppearance {
                                viewState.trigger(.setWidgetAppearance(editorDraft))
                            }
                            showStyleEditor = false
                        }
                        .disabled(loadingBackground)
                    }
                }
                .tint(AnyMetricsAsset.Assets.baseText.swiftUIColor)
            }
            .navigationViewStyle(.stack)
        }

        private var selectedDesignPreview: some View {
            designPreview(
                metric: previewMetric(appearance: viewState.state.widgetAppearance),
                size: Constants.metricViewSize
            )
            .padding(.bottom, 4)
        }

        private func isShownInDesign(_ kind: WidgetElementKind) -> Bool {
            let appearance = viewState.state.widgetAppearance
            let small = appearance.small.element(kind: kind)?.isVisible ?? true
            let medium = appearance.medium.element(kind: kind)?.isVisible ?? true
            return small || medium
        }

        private func designPreview(metric: Metric, size: CGFloat) -> some View {
            MetricWidgetDesignView(
                metric: metric,
                palette: .widget(),
                useGlassEffect: metric.resolvedAppearance.small.background.usesGlassEffect,
                matchWidgetMetrics: false
            )
            .frame(width: size, height: size, alignment: .center)
        }

        private var designActionsMenu: some View {
            Menu {
                Button(AnyMetricsStrings.Addmetric.Design.editDesign) {
                    openAfterMenu {
                        editorDraft = viewState.state.widgetAppearance
                        showStyleEditor = true
                    }
                }
                Button(AnyMetricsStrings.Addmetric.Design.importStyle) {
                    openAfterMenu { showStyleImporter = true }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(AnyMetricsStrings.Addmetric.Design.editSelected)
                        .font(Constants.mainButtonFont)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                }
                .foregroundColor(AnyMetricsAsset.Assets.baseText.swiftUIColor)
                .padding(.vertical, 12)
                .padding(.horizontal, 20)
                .background(AnyMetricsAsset.Assets.galleryItemBackground.swiftUIColor)
                .clipShape(RoundedRectangle(cornerRadius: 30))
                .contentShape(RoundedRectangle(cornerRadius: 30))
            }
            .buttonStyle(.plain)
        }

        /// Menu dismissal and a sheet in the same turn cancel each other.
        private func openAfterMenu(_ present: @escaping () -> Void) {
            DispatchQueue.main.async(execute: present)
        }

        private func previewMetric(appearance: WidgetAppearance) -> Metric {
            var form = viewState.state
            if form.titleIsEmpty { form.title = "—" }
            form.widgetAppearance = appearance
            return Metric(formState: form, requestState: requestViewState.state, preview: preview)
                ?? .empty(id: form.id)
        }

        private func refreshPreviewImagePath() {
            if let data = requestViewState.state.responseImageData {
                preview.update(data)
            }
        }

        private func scheduleDismissLock() {
            dismissLockWorkItem?.cancel()
            let work = DispatchWorkItem {
                allowDismissed = false
            }
            dismissLockWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
        }

        private func handleStyleImport(_ result: Result<[URL], Error>) {
            switch result {
            case .failure:
                styleImportError = AnyMetricsStrings.Addmetric.Design.importStyleError
            case .success(let urls):
                guard let url = urls.first else {
                    styleImportError = AnyMetricsStrings.Addmetric.Design.importStyleError
                    return
                }
                importTask?.cancel()
                importTask = Task { @MainActor in
                    defer { if !Task.isCancelled { importTask = nil } }
                    do {
                        let appearance = try await WidgetStyleImport.load(from: url)
                        try Task.checkCancellation()
                        viewState.trigger(.setWidgetAppearance(appearance))
                    } catch {
                        guard !Task.isCancelled else { return }
                        styleImportError = AnyMetricsStrings.Addmetric.Design.importStyleError
                    }
                }
            }
        }

        func enableNextButton() -> Bool {
            Metric.canSave(from: viewState.state, requestState: requestViewState.state)
        }

        private func applyDefaultTitleIfNeeded() {
            let current = viewState.state.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard current.isEmpty,
                  let defaultTitle = Metric.defaultTitle(from: requestViewState.state.requestUrl)
            else { return }
            viewState.trigger(.setTitle(defaultTitle))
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

}
