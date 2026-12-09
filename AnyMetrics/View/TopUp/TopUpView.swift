import SwiftUI
import AnyMetricsShared
import VVSI

struct TopUpView: View {

    @StateObject
    var viewState: ViewState<Interactor>
    @ObservedObject
    private var session = AuthSession.shared
    @Environment(\.colorScheme)
    private var colorScheme
    @State
    private var errorMessage: String?
    @State
    private var didLoad = false
    @State
    private var didPurchase = false
    @State
    var showsMemberPrices = false
    private var showsModePicker: Bool
    private var source: String
    private var onPurchased: () -> Void

    init(
        balance: Int,
        paid: Bool,
        mode: PurchaseMode = .credits,
        showsModePicker: Bool = true,
        source: String = AnalyticsEvents.PaywallSource.profile,
        store: CreditProductLoading? = nil,
        onPurchased: @escaping () -> Void = {}
    ) {
        let resolved = store ?? (isPreview ? PreviewCreditStore() : StoreKitCreditStore())
        _viewState = StateObject(
            wrappedValue: ViewState(
                Interactor(balance: balance, paid: paid, mode: mode, source: source, store: resolved)
            )
        )
        self.showsModePicker = showsModePicker
        self.source = source
        self.onPurchased = onPurchased
    }

    var body: some View {
        screen
            .accessibilityIdentifier("topup.root")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(alignment: .top) {
                RobotGradientWash(
                    direction: .down,
                    style: robotStyle,
                    softness: colorScheme == .dark ? 1 : 0.92,
                    opacity: washOpacity
                )
                .frame(height: Constants.glowHeight)
                .ignoresSafeArea(edges: .top)
                .animation(.easeInOut(duration: 0.35), value: viewState.state.mode)
            }
            .background(Color(uiColor: .systemBackground))
            .navigationTitle(AnyMetricsStrings.Profile.topUp)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if isPro {
                            Button(AnyMetricsStrings.TopUp.Pro.cancelSubscription) {
                                viewState.trigger(.manageSubscription)
                            }
                        }
                        Button(AnyMetricsStrings.TopUp.restore) {
                            viewState.trigger(.restore)
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .disabled(viewState.state.isPurchasing)
                    .accessibilityLabel(AnyMetricsStrings.TopUp.more)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                purchaseBar
            }
            .onAppear {
                guard !didLoad else { return }
                didLoad = true
                AnalyticsEvents.paywallViewed(
                    source: source,
                    mode: viewState.state.mode.rawValue,
                    isSignedIn: session.isSignedIn,
                    balance: viewState.state.balance
                )
                viewState.trigger(.load)
            }
            .onDisappear {
                guard didLoad, !didPurchase else { return }
                AnalyticsEvents.paywallDismissed(
                    source: source,
                    mode: viewState.state.mode.rawValue
                )
            }
            .onReceive(viewState.notifications) { notification in
                switch notification {
                case .error(let message):
                    if !message.isEmpty {
                        errorMessage = message
                    }
                case .purchased:
                    didPurchase = true
                    showsMemberPrices = false
                    onPurchased()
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
            .sheet(isPresented: $showsMemberPrices) {
                MemberPricesSheet(
                    memberOffers: viewState.state.memberOffers,
                    regularOffers: viewState.state.regularOffers,
                    isLoading: viewState.state.isLoading,
                    loadFailed: viewState.state.loadFailed,
                    onClose: { showsMemberPrices = false }
                )
            }
    }

    /// Active Pro keeps the black face on every tab; browsing Pro still previews it.
    var robotStyle: RobotFaceView.Style {
        if isPro || viewState.state.mode == .subscription {
            return .premium
        }
        return .standard
    }

    var isPro: Bool {
        session.account?.subscription.pro == true
    }

    private var washOpacity: CGFloat {
        if robotStyle == .premium {
            return colorScheme == .dark ? 0.4 : 0.28
        }
        return colorScheme == .dark ? 0.24 : 0.5
    }

    private var screen: some View {
        ScrollView {
            VStack(spacing: 24) {
                header
                if showsModePicker {
                    modePicker
                }
                packs
            }
            .padding(.horizontal, Constants.horizontalPadding)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            RobotFaceView(size: Constants.robotSize, kind: .glance, style: robotStyle)
            Text(headline)
                .font(Constants.fontTitle)
                .foregroundColor(Constants.textColor)
            Text(subtitle)
                .font(Constants.fontSubtitle)
                .foregroundColor(Constants.secondaryColor)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .animation(.easeInOut(duration: 0.25), value: viewState.state.mode)
    }

    private var headline: String {
        switch viewState.state.mode {
        case .credits:
            return AnyMetricsStrings.TopUp.headline
        case .subscription:
            return AnyMetricsStrings.TopUp.Pro.headline
        }
    }

    private var subtitle: String {
        switch viewState.state.mode {
        case .credits:
            return AnyMetricsStrings.TopUp.subtitle
        case .subscription:
            return AnyMetricsStrings.TopUp.Pro.subtitle
        }
    }

    private var modePicker: some View {
        Picker(AnyMetricsStrings.TopUp.Mode.title, selection: modeBinding) {
            Text(AnyMetricsStrings.TopUp.Mode.credits).tag(PurchaseMode.credits)
            Text(AnyMetricsStrings.TopUp.Mode.pro).tag(PurchaseMode.subscription)
        }
        .pickerStyle(.segmented)
        .disabled(viewState.state.isPurchasing)
        .accessibilityIdentifier("topup.mode")
    }

    private var modeBinding: Binding<PurchaseMode> {
        Binding(
            get: { viewState.state.mode },
            set: { newMode in
                guard newMode != viewState.state.mode, !viewState.state.isPurchasing else { return }
                ImpactHelper.impactLight()
                viewState.trigger(.setMode(newMode))
            }
        )
    }

    @ViewBuilder
    private var packs: some View {
        switch viewState.state.mode {
        case .credits:
            creditPacks
        case .subscription:
            subscriptionContent
        }
    }

    func emptyState(message: String) -> some View {
        VStack(spacing: 16) {
            Text(message)
                .font(Constants.fontSubtitle)
                .foregroundColor(Constants.secondaryColor)
                .multilineTextAlignment(.center)
            retryButton
        }
        .frame(maxWidth: .infinity)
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
    }
}

#Preview {
    NavigationStack {
        TopUpView(balance: 0, paid: false)
    }
}

#Preview("Pro") {
    NavigationStack {
        TopUpView(balance: 2, paid: true, mode: .subscription)
    }
}
