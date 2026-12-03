import SwiftUI

extension View {
    /// When `requested` flips to `true`, ensures sign-in and Pro, then runs `action`.
    /// Not signed in → Profile sign-in. Signed in without Pro → TopUp subscription.
    func requiresPro(_ requested: Binding<Bool>, action: @escaping () -> Void) -> some View {
        modifier(RequiresProModifier(requested: requested, action: action))
    }
}

// MARK: - Modifier

private struct RequiresProModifier: ViewModifier {

    @Binding var requested: Bool
    let action: () -> Void

    @ObservedObject
    private var session = AuthSession.shared

    @State
    private var showSignIn = false
    @State
    private var showTopUp = false
    @State
    private var pending = false

    private var isPro: Bool {
        session.account?.subscription.pro == true
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: requested) { isRequested in
                guard isRequested else { return }
                requested = false
                begin()
            }
            .sheet(isPresented: $showSignIn, onDismiss: finishSignIn) {
                ProfileView(dismissOnSignIn: true)
            }
            .sheet(isPresented: $showTopUp, onDismiss: finishTopUp) {
                ProAccessTopUpSheet(
                    balance: session.account?.balance ?? 0,
                    paid: session.account?.paid ?? false,
                    onClose: { showTopUp = false },
                    onPurchased: { showTopUp = false }
                )
            }
    }

    private func begin() {
        if session.isSignedIn, isPro {
            action()
            return
        }
        pending = true
        if !session.isSignedIn {
            showSignIn = true
        } else {
            showTopUp = true
        }
    }

    private func finishSignIn() {
        guard pending else { return }
        guard session.isSignedIn else {
            pending = false
            return
        }
        if isPro {
            complete()
        } else {
            showTopUp = true
        }
    }

    private func finishTopUp() {
        guard pending else { return }
        guard isPro else {
            pending = false
            return
        }
        complete()
    }

    private func complete() {
        pending = false
        action()
    }
}

// MARK: - TopUp sheet

private struct ProAccessTopUpSheet: View {

    let balance: Int
    let paid: Bool
    let onClose: () -> Void
    let onPurchased: () -> Void

    private let textColor = AnyMetricsAsset.Assets.baseText.swiftUIColor

    var body: some View {
        NavigationStack {
            TopUpView(
                balance: balance,
                paid: paid,
                mode: .subscription,
                showsModePicker: false,
                onPurchased: onPurchased
            )
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        ImpactHelper.impactButton()
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(textColor)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AnyMetricsStrings.Common.close)
                }
            }
        }
    }
}
