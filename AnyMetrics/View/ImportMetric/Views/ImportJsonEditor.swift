import SwiftUI
import AnyMetricsShared

extension ImportMetricView {

    struct JsonEditor: View {
        @Binding var text: String
        var isFocused: FocusState<Bool>.Binding

        var body: some View {
            TextEditor(text: $text)
                .font(Constants.fontEditor)
                .foregroundColor(Constants.textColor)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .focused(isFocused)
                .padding(10)
                .modifier(EditorBackgroundModifier())
                .background(Constants.cardBackground)
                .cornerRadius(Constants.editorCorner)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(AnyMetricsStrings.Import.placeholder)
                            .font(Constants.fontEditor)
                            .foregroundColor(Constants.secondaryColor)
                            .padding(.horizontal, 14)
                            .padding(.top, 18)
                            .allowsHitTesting(false)
                    }
                }
        }
    }
}

private struct EditorBackgroundModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.scrollContentBackground(.hidden)
    }
}
