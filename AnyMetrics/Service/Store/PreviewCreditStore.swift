import Foundation

/// Static StoreKit stand-in for SwiftUI Previews. Prices are fake; product IDs match the catalog.
final class PreviewCreditStore: CreditProductLoading {

    func load(forPro: Bool) async throws -> [CreditOffer] {
        CreditOffer.listed(Self.creditRecords, forPro: forPro)
    }

    func loadSubscriptions() async throws -> [SubscriptionOffer] {
        SubscriptionOffer.listed(Self.subscriptionRecords)
    }

    func purchase(productID: String) async throws -> BuilderAPI.AppleTransactionResult {
        throw CreditPurchaseError.unavailable
    }

    func recover() async -> BuilderAPI.AppleTransactionResult? {
        nil
    }

    func restore() async throws -> BuilderAPI.AppleTransactionResult? {
        nil
    }

    private static let creditRecords: [CreditOffer.Record] = [
        CreditOffer.Record(
            id: "app.anymetrics.credits.5",
            displayName: "Credits 5",
            displayPrice: "$4.99",
            price: Decimal(string: "4.99") ?? 4.99,
            currencyCode: "USD",
            locale: Locale(identifier: "en_US")
        ),
        CreditOffer.Record(
            id: "app.anymetrics.credits.15",
            displayName: "Credits 15",
            displayPrice: "$9.99",
            price: Decimal(string: "9.99") ?? 9.99,
            currencyCode: "USD",
            locale: Locale(identifier: "en_US")
        ),
        CreditOffer.Record(
            id: "app.anymetrics.credits.40",
            displayName: "Credits 40",
            displayPrice: "$19.99",
            price: Decimal(string: "19.99") ?? 19.99,
            currencyCode: "USD",
            locale: Locale(identifier: "en_US")
        ),
        CreditOffer.Record(
            id: "app.anymetrics.credits.5.member",
            displayName: "Credits 5",
            displayPrice: "$3.99",
            price: Decimal(string: "3.99") ?? 3.99,
            currencyCode: "USD",
            locale: Locale(identifier: "en_US")
        ),
        CreditOffer.Record(
            id: "app.anymetrics.credits.15.member",
            displayName: "Credits 15",
            displayPrice: "$7.99",
            price: Decimal(string: "7.99") ?? 7.99,
            currencyCode: "USD",
            locale: Locale(identifier: "en_US")
        ),
        CreditOffer.Record(
            id: "app.anymetrics.credits.40.member",
            displayName: "Credits 40",
            displayPrice: "$15.99",
            price: Decimal(string: "15.99") ?? 15.99,
            currencyCode: "USD",
            locale: Locale(identifier: "en_US")
        )
    ]

    private static let subscriptionRecords: [SubscriptionOffer.Record] = [
        SubscriptionOffer.Record(
            id: "app.anymetrics.pro.monthly",
            displayName: "Pro",
            displayPrice: "$4.99",
            price: Decimal(string: "4.99") ?? 4.99,
            currencyCode: "USD",
            period: .month
        )
    ]
}
