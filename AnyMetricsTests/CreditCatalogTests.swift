import XCTest
@testable import AnyMetrics

final class CreditCatalogTests: XCTestCase {

    func testProductsMatchTheServerMap() {
        XCTAssertEqual(
            CreditCatalog.products,
            [
                CreditProduct(id: "app.anymetrics.credits.5", credits: 5),
                CreditProduct(id: "app.anymetrics.credits.15", credits: 15),
                CreditProduct(id: "app.anymetrics.credits.40", credits: 40),
                CreditProduct(id: "app.anymetrics.credits.5.member", credits: 5),
                CreditProduct(id: "app.anymetrics.credits.15.member", credits: 15),
                CreditProduct(id: "app.anymetrics.credits.40.member", credits: 40)
            ]
        )
        XCTAssertEqual(CreditCatalog.identifiers, CreditCatalog.products.map(\.id))
    }

    func testListedOffersDropUnknownProductsAndLeadWithTheHighestPrice() {
        let offers = CreditOffer.listed([
            record("app.anymetrics.credits.40", name: "Forty", price: "19.99"),
            record("app.anymetrics.credits.other", name: "Other", price: "1.00"),
            record("app.anymetrics.credits.5", name: "Five", price: "4.99")
        ])

        XCTAssertEqual(offers.map(\.id), [
            "app.anymetrics.credits.40",
            "app.anymetrics.credits.5"
        ])
        XCTAssertEqual(offers.map(\.credits), [40, 5])
        XCTAssertEqual(offers.first?.displayName, "Forty")
        XCTAssertEqual(offers.first?.displayPrice, "$19.99")
        XCTAssertTrue(offers[0].isBest)
        XCTAssertFalse(offers[1].isBest)
    }

    func testBestPackShowsTheSavingAgainstTheSmallestPack() throws {
        let offers = CreditOffer.listed([
            record("app.anymetrics.credits.5", name: "Five", price: "4.99"),
            record("app.anymetrics.credits.15", name: "Fifteen", price: "9.99"),
            record("app.anymetrics.credits.40", name: "Forty", price: "19.99")
        ])

        let five = try XCTUnwrap(offers.first { $0.credits == 5 })
        let fifteen = try XCTUnwrap(offers.first { $0.credits == 15 })
        let forty = try XCTUnwrap(offers.first { $0.credits == 40 })

        XCTAssertEqual(offers.map(\.credits), [40, 15, 5])
        XCTAssertTrue(forty.isBest)
        XCTAssertEqual(forty.savingsPercent, 50)
        XCTAssertEqual(fifteen.savingsPercent, 33)
        XCTAssertNil(five.savingsPercent)
        XCTAssertEqual(forty.perCreditPrice, "$0.50")
        XCTAssertEqual(fifteen.perCreditPrice, "$0.67")
        XCTAssertEqual(five.perCreditPrice, "$1.00")
    }

    func testProTierShowsOnlyMemberProducts() {
        let offers = CreditOffer.listed(
            [
                record("app.anymetrics.credits.5", name: "Five", price: "4.99"),
                record("app.anymetrics.credits.15", name: "Fifteen", price: "9.99"),
                record("app.anymetrics.credits.40", name: "Forty", price: "19.99"),
                record("app.anymetrics.credits.5.member", name: "Five Pro", price: "3.99"),
                record("app.anymetrics.credits.15.member", name: "Fifteen Pro", price: "7.99"),
                record("app.anymetrics.credits.40.member", name: "Forty Pro", price: "15.99")
            ],
            forPro: true
        )

        XCTAssertEqual(offers.map(\.id), [
            "app.anymetrics.credits.40.member",
            "app.anymetrics.credits.15.member",
            "app.anymetrics.credits.5.member"
        ])
        XCTAssertEqual(offers.map(\.credits), [40, 15, 5])
        XCTAssertTrue(offers.allSatisfy { CreditCatalog.isMember($0.id) })
    }

    func testProSavingsCompareMemberPackToRegularPack() throws {
        let records = [
            record("app.anymetrics.credits.5", name: "Five", price: "4.99"),
            record("app.anymetrics.credits.15", name: "Fifteen", price: "9.99"),
            record("app.anymetrics.credits.40", name: "Forty", price: "19.99"),
            record("app.anymetrics.credits.5.member", name: "Five Pro", price: "3.99"),
            record("app.anymetrics.credits.15.member", name: "Fifteen Pro", price: "7.99"),
            record("app.anymetrics.credits.40.member", name: "Forty Pro", price: "15.99")
        ]
        let regular = CreditOffer.listed(records, forPro: false)
        let member = CreditOffer.listed(records, forPro: true)

        let fortyMember = try XCTUnwrap(member.first { $0.credits == 40 })
        let fortyRegular = try XCTUnwrap(regular.first { $0.credits == 40 })
        let fiveMember = try XCTUnwrap(member.first { $0.credits == 5 })
        let fiveRegular = try XCTUnwrap(regular.first { $0.credits == 5 })

        // Pro vs regular (~20%), not volume discount inside member (~50%).
        XCTAssertEqual(fortyMember.proSavingsPercent(comparedTo: fortyRegular), 20)
        XCTAssertEqual(fiveMember.proSavingsPercent(comparedTo: fiveRegular), 20)
        XCTAssertEqual(fortyMember.savingsPercent, 50)
        XCTAssertNil(fiveMember.savingsPercent)
        XCTAssertNil(fortyMember.proSavingsPercent(comparedTo: fiveRegular))
        XCTAssertEqual(
            CreditOffer.maxProSavingsPercent(memberOffers: member, regularOffers: regular),
            20
        )
    }

    func testFreeTierIgnoresMemberProducts() {
        let offers = CreditOffer.listed(
            [
                record("app.anymetrics.credits.5", name: "Five", price: "4.99"),
                record("app.anymetrics.credits.5.member", name: "Five Pro", price: "3.99"),
                record("app.anymetrics.credits.40.member", name: "Forty Pro", price: "15.99")
            ],
            forPro: false
        )

        XCTAssertEqual(offers.map(\.id), ["app.anymetrics.credits.5"])
        XCTAssertFalse(CreditCatalog.isMember("app.anymetrics.credits.5"))
        XCTAssertTrue(CreditCatalog.isMember("app.anymetrics.credits.5.member"))
    }

    func testUnknownProductHasNoCreditAmount() {
        XCTAssertNil(CreditCatalog.credits(for: "app.anymetrics.credits.10"))
        XCTAssertEqual(CreditCatalog.credits(for: "app.anymetrics.credits.15"), 15)
        XCTAssertEqual(CreditCatalog.credits(for: "app.anymetrics.credits.15.member"), 15)
    }

    func testSubscriptionCatalogMatchesServerProduct() {
        XCTAssertEqual(
            SubscriptionCatalog.products,
            [SubscriptionProduct(id: "app.anymetrics.pro.monthly", period: .month)]
        )
        XCTAssertTrue(SubscriptionCatalog.contains("app.anymetrics.pro.monthly"))
        XCTAssertFalse(SubscriptionCatalog.contains("app.anymetrics.credits.5"))
    }

    func testListedSubscriptionsDropUnknownProducts() {
        let offers = SubscriptionOffer.listed([
            SubscriptionOffer.Record(
                id: "app.anymetrics.pro.yearly",
                displayName: "Yearly",
                displayPrice: "$49.99",
                price: Decimal(string: "49.99") ?? 49.99,
                currencyCode: "USD",
                period: .year
            ),
            SubscriptionOffer.Record(
                id: "app.anymetrics.pro.monthly",
                displayName: "Pro",
                displayPrice: "$4.99",
                price: Decimal(string: "4.99") ?? 4.99,
                currencyCode: "USD",
                period: .unknown
            )
        ])

        XCTAssertEqual(offers.map(\.id), ["app.anymetrics.pro.monthly"])
        XCTAssertEqual(offers.first?.period, .month)
        XCTAssertEqual(offers.first?.displayPrice, "$4.99")
    }

    private func record(_ id: String, name: String, price: String) -> CreditOffer.Record {
        CreditOffer.Record(
            id: id,
            displayName: name,
            displayPrice: "$\(price)",
            price: Decimal(string: price) ?? 0,
            currencyCode: "USD",
            locale: Locale(identifier: "en_US")
        )
    }
}
