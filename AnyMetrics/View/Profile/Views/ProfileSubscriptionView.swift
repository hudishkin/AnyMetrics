import SwiftUI
import StoreKit
import UIKit
import AnyMetricsShared

/// Pro subscription details: plan, next billing, and App Store cancellation.
struct ProfileSubscriptionView: View {
    private typealias Constants = ProfileView.Constants
    private typealias TopUp = TopUpView.Constants

    @ObservedObject
    private var session = AuthSession.shared
    @State
    private var errorMessage: String?
    @State
    private var isManaging = false

    private var subscription: BuilderAPI.Subscription {
        session.account?.subscription ?? .none
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                detailsCard
                cancelSection
            }
            .padding(.horizontal, Constants.horizontalPadding)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Color(uiColor: .systemBackground))
        .navigationTitle(AnyMetricsStrings.Profile.subscription)
        .navigationBarTitleDisplayMode(.inline)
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
    }

    private var header: some View {
        VStack(spacing: 12) {
            Image(systemName: "crown.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(TopUp.badgeInk)
                .frame(width: 56, height: 56)
                .background {
                    Circle().fill(accentFill)
                }
            Text(AnyMetricsStrings.TopUp.Pro.headline)
                .font(Constants.fontTitle)
                .foregroundColor(Constants.textColor)
            Text(statusTitle)
                .font(Constants.fontBody)
                .foregroundColor(Constants.secondaryColor)
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        .padding(.top, 8)
    }

    private var detailsCard: some View {
        VStack(spacing: 0) {
            detailRow(
                title: AnyMetricsStrings.Profile.subscriptionPlan,
                value: AnyMetricsStrings.Profile.subscriptionPro
            )
            divider
            detailRow(
                title: AnyMetricsStrings.Profile.subscriptionStatus,
                value: statusTitle
            )
            if let periodLabel, let periodDate {
                divider
                detailRow(title: periodLabel, value: formatDate(periodDate))
            }
            if subscription.status == .grace, let grace = subscription.graceEndsAt {
                divider
                detailRow(
                    title: AnyMetricsStrings.Profile.subscriptionGraceEnds,
                    value: formatDate(grace)
                )
            }
            if let autoRenewing = subscription.autoRenewing {
                divider
                detailRow(
                    title: AnyMetricsStrings.Profile.subscriptionAutoRenew,
                    value: autoRenewing
                        ? AnyMetricsStrings.Profile.subscriptionOn
                        : AnyMetricsStrings.Profile.subscriptionOff
                )
            }
        }
        .padding(.horizontal, 16)
        .background(Constants.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: Constants.cardCorner, style: .continuous))
    }

    private var cancelSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(AnyMetricsStrings.Profile.subscriptionCancelHowto)
                .font(TopUp.fontCaption)
                .foregroundColor(Constants.secondaryColor)
                .fixedSize(horizontal: false, vertical: true)
            PrimaryActionButton(
                title: AnyMetricsStrings.TopUp.Pro.cancelSubscription,
                isLoading: isManaging,
                accessibilityIdentifier: "profile.subscription.manage"
            ) {
                Task { await manageSubscription() }
            }
        }
    }

    private func detailRow(title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(Constants.fontRow)
                .foregroundColor(Constants.textColor)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
                .font(Constants.fontValue)
                .foregroundColor(Constants.secondaryColor)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }

    private var divider: some View {
        Rectangle()
            .fill(Constants.secondaryColor.opacity(0.16))
            .frame(height: 1)
    }

    private var accentFill: LinearGradient {
        LinearGradient(gradient: TopUp.accent, startPoint: .leading, endPoint: .trailing)
    }

    private var statusTitle: String {
        switch subscription.status {
        case .grace:
            return AnyMetricsStrings.Profile.subscriptionStatusGrace
        case .active, .none, .expired, .revoked:
            return AnyMetricsStrings.Profile.subscriptionStatusActive
        }
    }

    /// Renewing → next billing; cancelled → access until the paid period ends.
    private var periodLabel: String? {
        guard subscription.currentPeriodEnd != nil else { return nil }
        if subscription.autoRenewing == false {
            return AnyMetricsStrings.Profile.subscriptionAccessUntil
        }
        return AnyMetricsStrings.Profile.subscriptionNextBilling
    }

    private var periodDate: Date? {
        subscription.currentPeriodEnd
    }

    private func formatDate(_ date: Date) -> String {
        date.formatted(date: .long, time: .omitted)
    }

    @MainActor
    private func manageSubscription() async {
        guard !isManaging else { return }
        isManaging = true
        defer { isManaging = false }

        AnalyticsEvents.subscriptionManageOpened(source: AnalyticsEvents.SubscriptionManageSource.profile)

        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else {
            errorMessage = AnyMetricsStrings.TopUp.unavailable
            return
        }

        do {
            try await AppStore.showManageSubscriptions(in: scene)
            _ = await AuthSession.shared.refreshAccount()
        } catch {
            errorMessage = ErrorMessageFormatter.message(for: error)
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        ProfileSubscriptionView()
            .onAppear {
                AuthSession.shared.remember(
                    BuilderAPI.Account(
                        user: BuilderAPI.User(
                            id: UUID(),
                            email: "ada@example.com",
                            name: "Ada Lovelace"
                        ),
                        balance: 12,
                        paid: true,
                        subscription: BuilderAPI.Subscription(
                            status: .active,
                            provider: "app_store",
                            productId: "app.anymetrics.pro.monthly",
                            currentPeriodEnd: Calendar.current.date(byAdding: .month, value: 1, to: Date()),
                            graceEndsAt: nil,
                            autoRenewing: true,
                            pro: true
                        )
                    )
                )
            }
    }
}
#endif
