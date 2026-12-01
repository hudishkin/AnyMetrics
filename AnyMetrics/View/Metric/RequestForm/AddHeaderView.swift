import SwiftUI

fileprivate enum Constants {
    static let imageArrow = Image(systemName: "arrow.right")
    static let spacing: CGFloat = 0
    static let buttonInset = EdgeInsets(top: 20, leading: -20, bottom: 0, trailing: -20)
    static let formInset = EdgeInsets(top: -20, leading: 0, bottom: 0, trailing: 0)
}

struct AddHeaderView: View {

    enum Mode {
        case add
        case edit
    }

    let mode: Mode
    var action: (String, String) -> Void
    var onDelete: (() -> Void)?

    @State
    var headerName: String
    @State
    var headerValue: String
    @Environment(\.presentationMode)
    var presentationMode: Binding<PresentationMode>

    init(
        mode: Mode = .add,
        headerName: String = "",
        headerValue: String = "",
        onDelete: (() -> Void)? = nil,
        action: @escaping (String, String) -> Void
    ) {
        self.mode = mode
        self.action = action
        self.onDelete = onDelete
        _headerName = State(initialValue: headerName)
        _headerValue = State(initialValue: headerValue)
    }

    private var isEditing: Bool { mode == .edit }

    private var navigationTitle: String {
        isEditing
            ? AnyMetricsStrings.Httpheaders.Edit.title
            : AnyMetricsStrings.Httpheaders.Add.title
    }

    private var actionButtonTitle: String {
        isEditing
            ? AnyMetricsStrings.Httpheaders.Edit.button
            : AnyMetricsStrings.Httpheaders.Add.button
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    HStack {
                        TextField(AnyMetricsStrings.Httpheaders.enterName, text: $headerName)
                    }
                } footer: {
                    HStack {
                        NavigationLink {
                            SearchPickerView(
                                title: AnyMetricsStrings.Httpheaders.Select.title,
                                items: HTTP_HEADERS) { selectHeader in
                                self.headerName = selectHeader
                            }
                        } label: {
                            Text(AnyMetricsStrings.Httpheaders.selectFromList)
                                .foregroundColor(AnyMetricsAsset.Assets.baseText.swiftUIColor)
                            Constants.imageArrow
                                .foregroundColor(AnyMetricsAsset.Assets.baseText.swiftUIColor)
                        }
                    }
                }
                Section {
                    HStack {
                        TextField(AnyMetricsStrings.Httpheaders.enterValue, text: $headerValue)
                    }
                } footer: {
                    VStack {
                        VStack {
                            if let examples = HTTP_HEADER_EXAMPLE[self.headerName] {
                                NavigationLink {
                                    SearchPickerView(title: AnyMetricsStrings.Httpheaders.Select.valueTitle, items: examples) { selectedValue in
                                        self.headerValue = selectedValue
                                    }
                                } label: {
                                    Text(AnyMetricsStrings.Httpheaders.selectValuesFromList)
                                        .foregroundColor(AnyMetricsAsset.Assets.baseText.swiftUIColor)
                                    Constants.imageArrow
                                        .foregroundColor(AnyMetricsAsset.Assets.baseText.swiftUIColor)
                                    Spacer()
                                }
                                Divider()
                            }

                            Text(AnyMetricsStrings.Httpheaders.valueInformation)
                                .frame(maxHeight: .infinity)
                        }
                        HStack(alignment: .center, spacing: Constants.spacing, content: {
                            PrimaryActionButton(
                                title: actionButtonTitle,
                                isEnabled: !(headerName.isEmpty || headerValue.isEmpty)
                            ) {
                                action(headerName, headerValue)
                                presentationMode.wrappedValue.dismiss()
                            }
                        })
                        .padding(Constants.buttonInset)
                    }
                }
            }
            .padding(Constants.formInset)
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .destructiveAction) {
                    if isEditing, let onDelete {
                        Button {
                            onDelete()
                            presentationMode.wrappedValue.dismiss()
                        } label: {
                            Text(AnyMetricsStrings.Httpheaders.Actions.delete)
                                .foregroundColor(.red)
                        }
                    }
                }
            }
            .listStyle(PlainListStyle())
        }
    }
}


#if DEBUG
struct AddHeaderView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            AddHeaderView(mode: .add) { _, _ in }
                .preferredColorScheme(.light)
                .previewDisplayName("Add Mode")
            AddHeaderView(mode: .edit, headerName: "Content-Type", headerValue: "application/json") { _, _ in }
                .preferredColorScheme(.light)
                .previewDisplayName("Edit Mode")
        }
    }
}
#endif
