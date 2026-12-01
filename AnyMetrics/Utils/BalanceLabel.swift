import Foundation

enum BalanceLabel {
    /// Unpaid balance is the free remainder. After a purchase the same number is the credit balance.
    static func text(balance: Int, paid: Bool) -> String {
        if let free = freeCaption(balance: balance, paid: paid) {
            return free
        }
        return String(balance)
    }

    /// Shown only while the account still has complimentary attempts.
    static func freeCaption(balance: Int, paid: Bool) -> String? {
        guard !paid, balance > 0 else { return nil }
        return AnyMetricsStrings.Profile.freeAttempts(balance)
    }
}
