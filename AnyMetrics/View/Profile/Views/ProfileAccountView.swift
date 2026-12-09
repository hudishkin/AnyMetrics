import SwiftUI
import AnyMetricsShared

/// Signed-in profile: plan, balance, Pro, and generated items.
struct ProfileAccountView: View {
    private typealias Constants = ProfileView.Constants
    private typealias TopUp = TopUpView.Constants

    var account: BuilderAPI.Account
    var generatedCount: Int

    var body: some View {
        VStack(spacing: 28) {
            header
            VStack(spacing: 12) {
                proCard
                balanceCard
                generatedCard
            }
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            avatar(for: account.user)
            VStack(spacing: 8) {
                Text(displayName(account.user))
                    .font(Constants.fontTitle)
                    .foregroundColor(Constants.textColor)
                if let email = secondaryEmail(account.user) {
                    Text(email)
                        .font(Constants.fontBody)
                        .foregroundColor(Constants.secondaryColor)
                }
            }
            .multilineTextAlignment(.center)
        }
    }

    private var planBadge: some View {
        Text(planTitle)
            .font(TopUp.fontBadge)
            .lineLimit(1)
            .foregroundColor(isPro ? .white : Constants.avatarInitial)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background {
                if isPro {
                    Capsule()
                        .overlay { RobotFaceGradient(style: .premium) }
                        .clipShape(Capsule())
                } else {
                    Capsule().fill(Color.white.opacity(0.92))
                }
            }
            .accessibilityLabel("\(AnyMetricsStrings.Profile.subscription), \(planTitle)")
    }

    private var balanceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AnyMetricsStrings.Profile.balance)
                .font(Constants.fontValue)
                .foregroundColor(Constants.secondaryColor)
            HStack(alignment: .center, spacing: 12) {
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    Text(String(account.balance))
                        .font(Constants.fontBalance)
                        .foregroundColor(Constants.textColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    VStack(alignment: .leading, spacing: 2) {
                        if isFreeCredit {
                            Text(AnyMetricsStrings.Profile.freeCredit)
                                .font(TopUp.fontBadge)
                                .lineLimit(1)
                                .foregroundColor(TopUp.badgeInk)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(accentFill)
                                .clipShape(Capsule())
                        }
                        Text(creditUnit)
                            .font(Constants.fontRow)
                            .foregroundColor(Constants.secondaryColor)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                topUpButton
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Constants.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: Constants.cardCorner, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private var proCard: some View {
        NavigationLink {
            if isPro {
                ProfileSubscriptionView()
            } else {
                TopUpView(
                    balance: account.balance,
                    paid: account.paid,
                    mode: .subscription,
                    showsModePicker: false,
                    source: AnalyticsEvents.PaywallSource.profilePro
                )
            }
        } label: {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(isPro ? TopUp.badgeInk : Constants.textColor)
                    .frame(width: 36, height: 36)
                    .background {
                        Circle().fill(isPro ? AnyShapeStyle(accentFill) : AnyShapeStyle(TopUp.chipFill))
                    }
                VStack(alignment: .leading, spacing: 4) {
                    HighlightedTitle(
                        text: proCardTitle,
                        highlight: AnyMetricsStrings.Profile.subscriptionPro,
                        font: Constants.fontRow,
                        baseColor: Constants.textColor,
                        highlightStyle: .gradient(TopUp.accent)
                    )
                    Text(proCardDetail)
                        .font(TopUp.fontCaption)
                        .foregroundColor(Constants.secondaryColor)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                chevron
            }
            .padding(16)
            .background(Constants.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: Constants.cardCorner, style: .continuous))
            .overlay {
                if !isPro {
                    RoundedRectangle(cornerRadius: Constants.cardCorner, style: .continuous)
                        .strokeBorder(accentFill, lineWidth: 1.5)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private var generatedCard: some View {
        NavigationLink {
            GenerateHistoryView()
        } label: {
            accountRow(
                icon: "sparkles",
                title: AnyMetricsStrings.Profile.generatedItems,
                value: String(generatedCount)
            ) {
                chevron
            }
        }
        .buttonStyle(.plain)
        .background(Constants.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: Constants.cardCorner, style: .continuous))
    }

    private var topUpButton: some View {
        NavigationLink {
            TopUpView(
                balance: account.balance,
                paid: account.paid,
                source: AnalyticsEvents.PaywallSource.profile
            )
        } label: {
            Text(AnyMetricsStrings.Profile.topUp)
                .font(Constants.fontButton)
                .foregroundColor(AnyMetricsAsset.Assets.addMetricTint.swiftUIColor)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Constants.textColor)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AnyMetricsStrings.Profile.topUp)
        .accessibilityIdentifier("profile.topUp")
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(Constants.secondaryColor)
    }

    private var accentFill: LinearGradient {
        LinearGradient(gradient: TopUp.accent, startPoint: .leading, endPoint: .trailing)
    }

    private var isPro: Bool {
        account.subscription.pro
    }

    private var planTitle: String {
        isPro ? AnyMetricsStrings.Profile.subscriptionPro : AnyMetricsStrings.Profile.subscriptionFree
    }

    private var proCardTitle: String {
        isPro ? AnyMetricsStrings.Profile.managePro : AnyMetricsStrings.Profile.unlockPro
    }

    private var proCardDetail: String {
        isPro ? AnyMetricsStrings.Profile.manageProDetail : AnyMetricsStrings.Profile.unlockProDetail
    }

    private var isFreeCredit: Bool {
        BalanceLabel.freeCaption(balance: account.balance, paid: account.paid) != nil
    }

    private var creditUnit: String {
        let count = abs(account.balance) % 100
        let last = count % 10
        if Locale.current.language.languageCode?.identifier == "ru" {
            if last == 1, count != 11 {
                return AnyMetricsStrings.Profile.creditOne
            }
            if (2...4).contains(last), !(12...14).contains(count) {
                return AnyMetricsStrings.Profile.creditFew
            }
            return AnyMetricsStrings.Profile.creditMany
        }
        return account.balance == 1
            ? AnyMetricsStrings.Profile.creditOne
            : AnyMetricsStrings.Profile.creditMany
    }

    private func avatar(for user: BuilderAPI.User) -> some View {
        Circle()
            .fill(Constants.avatarGradient)
            .frame(width: Constants.avatarSize, height: Constants.avatarSize)
            .overlay {
                Text(initial(for: user))
                    .font(Constants.fontTitle)
                    .foregroundColor(Constants.avatarInitial)
                    .accessibilityHidden(true)
            }
            .overlay(alignment: .bottom) {
                planBadge
                    .offset(y: 5)
            }
    }

    private func accountRow<Trailing: View>(
        icon: String,
        title: String,
        value: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 24)
            Text(title)
                .font(Constants.fontRow)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
                .font(Constants.fontValue)
                .foregroundColor(Constants.secondaryColor)
            trailing()
        }
        .foregroundColor(Constants.textColor)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }

    private func displayName(_ user: BuilderAPI.User) -> String {
        if let name = trimmed(user.name) { return name }
        if let email = trimmed(user.email) { return email }
        return AnyMetricsStrings.Profile.nameUnknown
    }

    private func secondaryEmail(_ user: BuilderAPI.User) -> String? {
        guard trimmed(user.name) != nil else { return nil }
        return trimmed(user.email)
    }

    private func initial(for user: BuilderAPI.User) -> String {
        let source = displayName(user)
        return String(source.prefix(1)).uppercased()
    }

    private func trimmed(_ value: String?) -> String? {
        let text = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }
}

#if DEBUG
#Preview("Free") {
    NavigationStack {
        ScrollView {
            ProfileAccountView(
                account: BuilderAPI.Account(
                    user: BuilderAPI.User(
                        id: UUID(),
                        email: "ada@example.com",
                        name: "Ada Lovelace"
                    ),
                    balance: 3,
                    paid: false
                ),
                generatedCount: 2
            )
            .padding(24)
        }
    }
}

#Preview("Pro") {
    NavigationStack {
        ScrollView {
            ProfileAccountView(
                account: BuilderAPI.Account(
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
                ),
                generatedCount: 8
            )
            .padding(24)
        }
    }
}
#endif
