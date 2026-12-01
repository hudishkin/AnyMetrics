import XCTest
import AnyMetricsShared
@testable import AnyMetrics

final class CatalogSearchTests: XCTestCase {

    func testEmptyQuerySortsPersonalByCreatedDescending() {
        let older = metric(title: "A", created: Date(timeIntervalSince1970: 1))
        let newer = metric(title: "B", created: Date(timeIntervalSince1970: 2))

        let result = CatalogSearch.personal(metrics: [older, newer], query: "  ")

        XCTAssertEqual(result.map(\.title), ["B", "A"])
    }

    func testPersonalMatchesMeasureDescriptionAndAuthor() {
        let byMeasure = metric(title: "One", measure: "USD price")
        let byDescription = metric(title: "Two", description: "github stars")
        let byAuthor = metric(title: "Three", author: "CoinGecko")
        let miss = metric(title: "Four", measure: "count")

        XCTAssertEqual(
            CatalogSearch.personal(metrics: [byMeasure, miss], query: "usd").map(\.title),
            ["One"]
        )
        XCTAssertEqual(
            CatalogSearch.personal(metrics: [byDescription, miss], query: "stars").map(\.title),
            ["Two"]
        )
        XCTAssertEqual(
            CatalogSearch.personal(metrics: [byAuthor, miss], query: "gecko").map(\.title),
            ["Three"]
        )
    }

    func testRelevanceOrdersExactPrefixContainsMeasure() {
        let exact = metric(title: "Star", created: Date(timeIntervalSince1970: 1))
        let prefix = metric(title: "Stars", created: Date(timeIntervalSince1970: 4))
        let contains = metric(title: "My Stars", created: Date(timeIntervalSince1970: 5))
        let measure = metric(title: "Other", measure: "star count", created: Date(timeIntervalSince1970: 6))

        let result = CatalogSearch.personal(
            metrics: [measure, contains, prefix, exact],
            query: "star"
        )

        XCTAssertEqual(result.map(\.title), ["Star", "Stars", "My Stars", "Other"])
    }

    func testSameScoreBreaksTiesByCreatedDescending() {
        let older = metric(title: "Alpha Star", created: Date(timeIntervalSince1970: 1))
        let newer = metric(title: "Beta Star", created: Date(timeIntervalSince1970: 2))

        let result = CatalogSearch.personal(metrics: [older, newer], query: "star")

        XCTAssertEqual(result.map(\.title), ["Beta Star", "Alpha Star"])
    }

    func testGalleryMetricMatchKeepsOnlyHitsSortedByScore() {
        let items = [
            GalleryItem(
                name: "Dev",
                tags: "tools",
                metrics: [
                    metric(title: "Forks"),
                    metric(title: "Stars"),
                    metric(title: "Star Count")
                ]
            )
        ]

        let result = CatalogSearch.gallery(items: items, query: "star")

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].metrics.map(\.title), ["Stars", "Star Count"])
    }

    func testGalleryGroupMatchKeepsWholeGroupWithGroupScoreLast() {
        let items = [
            GalleryItem(
                name: "Crypto",
                tags: "coins,btc",
                metrics: [
                    metric(title: "Ethereum"),
                    metric(title: "Bitcoin")
                ]
            )
        ]

        let result = CatalogSearch.gallery(items: items, query: "crypto")

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].metrics.map(\.title), ["Ethereum", "Bitcoin"])
    }

    func testGalleryGroupMatchBoostsTitleHitsAboveGroupOnly() {
        let items = [
            GalleryItem(
                name: "Dev",
                tags: "github",
                metrics: [
                    metric(title: "Issues"),
                    metric(title: "GitHub Stars")
                ]
            )
        ]

        let result = CatalogSearch.gallery(items: items, query: "git")

        XCTAssertEqual(result[0].metrics.map(\.title), ["GitHub Stars", "Issues"])
    }

    func testMetricScoreTiers() {
        let exact = metric(title: "Star")
        let prefix = metric(title: "Stars")
        let contains = metric(title: "Any Star")
        let measure = metric(title: "X", measure: "star")
        let author = metric(title: "Y", author: "starlabs")

        XCTAssertEqual(CatalogSearch.metricScore(exact, query: "star"), CatalogSearch.Score.exactTitle)
        XCTAssertEqual(CatalogSearch.metricScore(prefix, query: "star"), CatalogSearch.Score.titlePrefix)
        XCTAssertEqual(CatalogSearch.metricScore(contains, query: "star"), CatalogSearch.Score.titleContains)
        XCTAssertEqual(CatalogSearch.metricScore(measure, query: "star"), CatalogSearch.Score.measure)
        XCTAssertEqual(CatalogSearch.metricScore(author, query: "star"), CatalogSearch.Score.descriptionOrAuthor)
        XCTAssertNil(CatalogSearch.metricScore(metric(title: "Nope"), query: "star"))
    }

    private func metric(
        title: String,
        measure: String = "count",
        description: String? = nil,
        author: String? = nil,
        created: Date = Date(timeIntervalSince1970: 0)
    ) -> Metric {
        Metric(
            id: UUID(),
            title: title,
            measure: measure,
            type: .json,
            request: RequestData(headers: [:], method: "GET", url: URL(string: "https://example.com")!),
            created: created,
            author: author,
            description: description
        )
    }
}
