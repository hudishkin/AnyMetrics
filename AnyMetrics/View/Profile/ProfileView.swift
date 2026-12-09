import SwiftUI
import AnyMetricsShared
import VVSI

struct ProfileView: View {

    /// Closes this screen as soon as sign-in succeeds. The profile sheet from the dashboard stays open.
    var dismissOnSignIn = false

    @StateObject
    private var viewState: ViewState<Interactor> = .init(Interactor())
    @Environment(\.dismiss)
    private var dismiss
    @State
    private var errorMessage: String?
    @State
    private var confirmLogOut = false
    @State
    private var confirmDeleteAccount = false
    @ObservedObject
    private var generation = GenerationJobService.shared

    var body: some View {
        NavigationStack {
            screen
                .accessibilityIdentifier("profile.root")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle(navigationTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        closeButton
                    }
                    if viewState.state.phase.isSignedIn {
                        ToolbarItem(placement: .topBarTrailing) {
                            accountMenu
                        }
                    }
                }
        }
        .interactiveDismissDisabled(true)
        .onAppear {
            viewState.trigger(.appear)
        }
        .onReceive(viewState.notifications) { notification in
            switch notification {
            case .error(let message) where !message.isEmpty:
                errorMessage = message
            case .signedIn:
                guard dismissOnSignIn else { return }
                dismiss()
            case .error:
                break
            }
        }
        .alert(AnyMetricsStrings.Common.error, isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button(AnyMetricsStrings.Common.ok, role: .cancel) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
        .alert(AnyMetricsStrings.Profile.logOut, isPresented: $confirmLogOut) {
            Button(AnyMetricsStrings.Profile.logOut, role: .destructive) {
                viewState.trigger(.logOut)
            }
            Button(AnyMetricsStrings.Common.close, role: .cancel) {}
        } message: {
            Text(AnyMetricsStrings.Profile.logOutConfirm)
        }
        .alert(AnyMetricsStrings.Profile.deleteAccount, isPresented: $confirmDeleteAccount) {
            Button(AnyMetricsStrings.Profile.deleteAccount, role: .destructive) {
                viewState.trigger(.deleteAccount)
            }
            Button(AnyMetricsStrings.Common.close, role: .cancel) {}
        } message: {
            Text(AnyMetricsStrings.Profile.deleteAccountConfirm)
        }
    }

    private var navigationTitle: String {
        viewState.state.phase.isSignedIn
            ? AnyMetricsStrings.Profile.title
            : AnyMetricsStrings.Profile.signInHeading
    }

    @ViewBuilder
    private var screen: some View {
        switch viewState.state.phase {
        case .loading:
            centered {
                ProgressView()
            }
        case .account(let account):
            VStack(spacing: 0) {
                ScrollView {
                    ProfileAccountView(account: account, generatedCount: generatedCount)
                        .padding(.horizontal, Constants.horizontalPadding)
                        .padding(.top, 24)
                        .padding(.bottom, 16)
                }
                logoutButton
            }
            .task {
                guard !isPreview else { return }
                await GenerationJobService.shared.resume()
            }
        case .signIn(let providers, let signingIn):
            ProfileSignInView(
                providers: providers,
                signingIn: signingIn,
                onSignIn: { viewState.trigger(.signIn($0)) }
            )
        case .failed(let signedIn):
            ZStack {
                Text(signedIn
                     ? AnyMetricsStrings.Profile.loadFailed
                     : AnyMetricsStrings.Profile.signInUnavailable)
                    .font(Constants.fontBody)
                    .foregroundColor(Constants.secondaryColor)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, Constants.horizontalPadding)
                VStack(spacing: 12) {
                    Spacer()
                    retryButton
                    if signedIn {
                        logoutButton
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var generatedCount: Int {
        // Matches GenerateHistoryView: every accepted job spent a credit.
        generation.jobs.filter { $0.jobId != nil }.count
    }

    private func centered<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 20) {
            content()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var closeButton: some View {
        Button {
            ImpactHelper.impactButton()
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Constants.textColor)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AnyMetricsStrings.Common.close)
    }

    private var accountMenu: some View {
        Menu {
            Button(role: .destructive) {
                confirmDeleteAccount = true
            } label: {
                Text(AnyMetricsStrings.Profile.deleteAccount)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Constants.textColor)
                .frame(width: 44, height: 44)
        }
        .disabled(viewState.state.isSubmitting)
        .accessibilityLabel(AnyMetricsStrings.Profile.more)
    }

    @ViewBuilder
    private var logoutButton: some View {
        if viewState.state.phase.isSignedIn {
            actionButton(AnyMetricsStrings.Profile.logOut, role: .destructive) {
                confirmLogOut = true
            }
            .disabled(viewState.state.isSubmitting)
            .padding(.horizontal, Constants.horizontalPadding)
            .padding(.bottom, 16)
        }
    }

    private var retryButton: some View {
        Button {
            viewState.trigger(.load)
        } label: {
            Text(AnyMetricsStrings.Profile.retry)
                .font(Constants.fontRow)
                .foregroundColor(Constants.textColor)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Constants.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: Constants.cardCorner, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Constants.horizontalPadding)
    }

    private func actionButton(
        _ title: String,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(role: role, action: {
            ImpactHelper.impactButton()
            action()
        }) {
            Text(title)
                .foregroundColor(role == .destructive ? .red : Constants.textColor)
                .frame(maxWidth: .infinity)
                .padding()
        }
        .background(Constants.cardBackground)
        .cornerRadius(Constants.buttonCorner)
    }
}

#Preview {
    ProfileView()
}
