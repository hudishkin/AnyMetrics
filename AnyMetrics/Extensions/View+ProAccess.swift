import SwiftUI

extension View {
    /// When `requested` flips to `true`, ensures sign-in and Pro, then runs `action`.
    /// Not signed in → Profile sign-in. Signed in without Pro → TopUp subscription.
    func requiresPro(
        _ requested: Binding<Bool>,
        source: String = AnalyticsEvents.PaywallSource.analytics,
        action: @escaping () -> Void
    ) -> some View {
        modifier(RequiresProModifier(requested: requested, source: source, action: action))
    }
}

// MARK: - Modifier

private struct RequiresProModifier: ViewModifier {

    @Binding var requested: Bool
    let source: String
    let action: () -> Void

    @ObservedObject
    private var session = AuthSession.shared

    @State
    private var showSignIn = false
    @State
    private var showTopUp = false
    @State
    private var checkingAccount = false
    @State
    private var retrying = false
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
            .sheet(isPresented: $checkingAccount, onDismiss: finishAccountCheck) {
                VStack(spacing: 20) {
                    if session.isReady && session.hasSession && session.account == nil && !retrying {
                        Text(AnyMetricsStrings.Profile.loadFailed)
                        Button(AnyMetricsStrings.Profile.retry) {
                            retrying = true
                        }
                    } else {
                        ProgressView()
                    }
                    Button(AnyMetricsStrings.Common.close, role: .cancel) {
                        pending = false
                        checkingAccount = false
                    }
                }
                .presentationDetents([.height(220)])
                .task(id: retrying) {
                    guard retrying else { return }
                    await session.restore()
                    retrying = false
                }
                .onChange(of: accountResolved) { resolved in
                    if resolved { checkingAccount = false }
                }
                .onAppear {
                    if accountResolved { checkingAccount = false }
                }
            }
            .sheet(isPresented: $showSignIn, onDismiss: finishSignIn) {
                ProfileView(dismissOnSignIn: true)
            }
            .sheet(isPresented: $showTopUp, onDismiss: finishTopUp) {
                ProAccessTopUpSheet(
                    balance: session.account?.balance ?? 0,
                    paid: session.account?.paid ?? false,
                    source: source,
                    onClose: { showTopUp = false },
                    onPurchased: { showTopUp = false }
                )
            }
    }

    private var accountResolved: Bool {
        !session.hasSession || session.account != nil
    }

    private func begin() {
        pending = true
        if !accountResolved {
            checkingAccount = true
        } else if isPro && session.hasSession {
            complete()
        } else {
            AnalyticsEvents.proFeatureLockedTapped(feature: source)
            if session.hasSession {
                showTopUp = true
            } else {
                showSignIn = true
            }
        }
    }

    private func finishAccountCheck() {
        guard pending, accountResolved else {
            pending = false
            return
        }
        begin()
    }

    private func finishSignIn() {
        guard pending, session.hasSession else {
            pending = false
            return
        }
        if session.account == nil {
            checkingAccount = true
        } else if isPro {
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
    let source: String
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
                source: source,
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
