#if DEBUG
import SwiftUI
import UIKit

struct DevMenuView: View {

    let onShowOnboarding: () -> Void
    let onShowReviewPrompt: () -> Void

    @Environment(\.dismiss)
    private var dismiss

    @ObservedObject
    private var push = PushNotificationService.shared

    @State
    private var showWidgetInstructions = false
    @State
    private var customURL = APIServerStore.shared.customURLString
    @State
    private var usesCustom = APIServerStore.shared.usesCustom
    @State
    private var selectedID = APIServerStore.shared.current.id
    @State
    private var customURLIsInvalid = false
    @State
    private var simulation = DevSettings.simulateGeneration
    @State
    private var pushBusy = false
    @State
    private var pushStatus: String?

    var body: some View {
        NavigationView {
            List {
                Section(AnyMetricsStrings.DevMenu.server) {
                    ForEach(APIServerStore.shared.builtIn) { server in
                        Button {
                            select(server)
                        } label: {
                            serverRow(
                                title: serverTitle(server),
                                subtitle: server.baseURL.absoluteString,
                                selected: !usesCustom && selectedID == server.id
                            )
                        }
                    }

                    serverRow(
                        title: AnyMetricsStrings.DevMenu.serverCustom,
                        subtitle: usesCustom ? APIServerStore.shared.current.baseURL.absoluteString : "",
                        selected: usesCustom
                    )

                    TextField(AnyMetricsStrings.DevMenu.serverUrlPlaceholder, text: $customURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .onChange(of: customURL) { _ in
                            customURLIsInvalid = false
                        }

                    Button(AnyMetricsStrings.DevMenu.serverApply) {
                        applyCustomURL()
                    }

                    if customURLIsInvalid {
                        Text(AnyMetricsStrings.DevMenu.serverInvalid)
                            .foregroundColor(.red)
                    }
                }

                Section {
                    Toggle(AnyMetricsStrings.DevMenu.simulation, isOn: $simulation)
                        .onChange(of: simulation) { value in
                            DevSettings.simulateGeneration = value
                        }
                } footer: {
                    Text(AnyMetricsStrings.DevMenu.simulationFooter)
                }

                Section(AnyMetricsStrings.DevMenu.push) {
                    Button {
                        copyPushToken()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(AnyMetricsStrings.DevMenu.pushToken)
                            Text(pushTokenLabel)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundColor(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                    .disabled(push.deviceToken == nil)

                    LabeledContent(AnyMetricsStrings.DevMenu.pushSandbox) {
                        Text(
                            PushNotificationService.apnsSandbox
                                ? AnyMetricsStrings.DevMenu.pushSandboxYes
                                : AnyMetricsStrings.DevMenu.pushSandboxNo
                        )
                        .foregroundColor(.secondary)
                    }

                    Button(AnyMetricsStrings.DevMenu.pushRequestToken) {
                        push.requestSystemToken()
                        pushStatus = nil
                    }

                    Button(AnyMetricsStrings.DevMenu.pushResend) {
                        Task { await resendPush() }
                    }
                    .disabled(pushBusy || push.deviceToken == nil)

                    if pushBusy {
                        ProgressView()
                    } else if let pushStatus {
                        Text(pushStatus)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Button(AnyMetricsStrings.DevMenu.showOnboarding) {
                    dismiss()
                    onShowOnboarding()
                }

                Button(AnyMetricsStrings.DevMenu.showWidgetInstructions) {
                    showWidgetInstructions = true
                }

                Button(AnyMetricsStrings.DevMenu.showReviewPrompt) {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        onShowReviewPrompt()
                    }
                }

                Button(AnyMetricsStrings.DevMenu.resetReview) {
                    ReviewHandler.reset()
                }
            }
            .navigationTitle(AnyMetricsStrings.DevMenu.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(AnyMetricsStrings.Common.close) {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showWidgetInstructions) {
                WidgetInstructionsView(metricTitle: "Some value") { _ in
                    showWidgetInstructions = false
                }
            }
        }
    }

    private var pushTokenLabel: String {
        push.deviceToken ?? AnyMetricsStrings.DevMenu.pushTokenMissing
    }

    private func copyPushToken() {
        guard let token = push.deviceToken, !token.isEmpty else { return }
        UIPasteboard.general.string = token
        pushStatus = AnyMetricsStrings.DevMenu.pushCopied
    }

    private func resendPush() async {
        pushBusy = true
        pushStatus = nil
        let result = await push.syncWithServer()
        pushBusy = false
        switch result {
        case .registered(let userId):
            pushStatus = userId == nil
                ? AnyMetricsStrings.DevMenu.pushStatusGuest
                : AnyMetricsStrings.DevMenu.pushStatusOk
        case .missingToken:
            pushStatus = AnyMetricsStrings.DevMenu.pushStatusMissing
        case .failed(let message):
            pushStatus = "\(AnyMetricsStrings.DevMenu.pushStatusFailed): \(message)"
        }
    }

    private func serverTitle(_ server: APIServer) -> String {
        switch server.id {
        case APIServer.local.id:
            return AnyMetricsStrings.DevMenu.serverLocal
        default:
            return server.baseURL.host ?? server.id
        }
    }

    private func serverRow(title: String, subtitle: String, selected: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
            if selected {
                Image(systemName: "checkmark")
            }
        }
    }

    private func select(_ server: APIServer) {
        APIServerStore.shared.selectBuiltIn(server.id)
        syncSelection()
        Task { await restoreAndRegisterPush() }
    }

    private func applyCustomURL() {
        guard APIServerStore.shared.selectCustom(urlString: customURL) else {
            customURLIsInvalid = true
            return
        }
        syncSelection()
        Task { await restoreAndRegisterPush() }
    }

    /// Each server keeps its own device rows, so the token is registered again after a switch.
    private func restoreAndRegisterPush() async {
        await AuthSession.shared.restore()
        await push.syncWithServer()
    }

    private func syncSelection() {
        let store = APIServerStore.shared
        usesCustom = store.usesCustom
        selectedID = store.current.id
        customURL = store.customURLString
        customURLIsInvalid = false
    }
}

#Preview {
    DevMenuView(onShowOnboarding: {}, onShowReviewPrompt: {})
}

enum DevSettings {
    private static let simulationKey = "dev.generate.simulation"

    static var simulateGeneration: Bool {
        get { UserDefaults.standard.bool(forKey: simulationKey) }
        set { UserDefaults.standard.set(newValue, forKey: simulationKey) }
    }
}
#endif
