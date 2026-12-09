import SwiftUI
import UniformTypeIdentifiers
import VVSI
import AnyMetricsShared

struct ImportMetricView: View {

    @StateObject
    private var viewState = ViewState(.init(), Interactor())

    @State
    private var showFileImporter = false
    @FocusState
    private var isEditorFocused: Bool

    @Environment(\.presentationMode)
    private var presentationMode: Binding<PresentationMode>

    var onImported: ((Metric) -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            JsonEditor(text: jsonTextBinding, isFocused: $isEditorFocused)
                .accessibilityIdentifier("import.editor")
                .padding(.horizontal, Constants.horizontalPadding)
                .padding(.top, 8)

            ValidationCard(
                validation: viewState.state.validation,
                duplicateIdFound: viewState.state.duplicateIdFound
            )
            .padding(.horizontal, Constants.horizontalPadding)
            .padding(.top, Constants.sectionSpacing)

            ChooseFileButton {
                isEditorFocused = false
                showFileImporter = true
            }
            .padding(.horizontal, Constants.horizontalPadding)
            .padding(.top, Constants.sectionSpacing)
            .padding(.bottom, 8)

            PrimaryActionButton(
                title: AnyMetricsStrings.Import.Button.title,
                isEnabled: viewState.state.validation.isValid
            ) {
                isEditorFocused = false
                viewState.trigger(.importMetric)
            }
            .padding(.horizontal, Constants.horizontalPadding)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("import.root")
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button {
                    isEditorFocused = false
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .semibold))
                }
                .accessibilityLabel(AnyMetricsStrings.Common.ok)
            }
        }
        .tint(Constants.textColor)
        .onAppear {
            viewState.trigger(.onAppear)
        }
        .onReceive(viewState.notifications) { notification in
            switch notification {
            case .imported(let metric):
                onImported?(metric)
                presentationMode.wrappedValue.dismiss()
            }
        }
        .alert(
            AnyMetricsStrings.Common.error,
            isPresented: errorAlertBinding
        ) {
            Button(AnyMetricsStrings.Common.ok) {
                viewState.trigger(.clearError)
            }
        } message: {
            Text(viewState.state.errorMessage ?? "")
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.json, .plainText],
            allowsMultipleSelection: false
        ) { result in
            viewState.trigger(.loadFile(result))
        }
    }

    private var jsonTextBinding: Binding<String> {
        Binding(
            get: { viewState.state.jsonText },
            set: { viewState.trigger(.setJsonText($0)) }
        )
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { viewState.state.errorMessage != nil },
            set: { if !$0 { viewState.trigger(.clearError) } }
        )
    }
}

#Preview {
    NavigationView {
        ImportMetricView()
            .navigationTitle(AnyMetricsStrings.Import.title)
            .navigationBarTitleDisplayMode(.inline)
    }
    .preferredColorScheme(.dark)
}
