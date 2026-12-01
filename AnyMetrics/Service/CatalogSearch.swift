import Foundation
import AnyMetricsShared

/// Offline catalog search for Gallery: field match + relevance score. Pure; no UI.
enum CatalogSearch {

    enum Score {
        static let exactTitle = 600
        static let titlePrefix = 500
        static let titleContains = 400
        static let measure = 300
        static let descriptionOrAuthor = 200
        static let group = 100
    }

    /// Empty query → `created` descending. Otherwise match + score, then `created` desc as tie-break.
    static func personal(metrics: [Metric], query: String) -> [Metric] {
        let needle = normalized(query)
        guard !needle.isEmpty else {
            return metrics.sorted { $0.created > $1.created }
        }
        return metrics
            .compactMap { metric -> (Metric, Int)? in
                guard let score = metricScore(metric, query: needle) else { return nil }
                return (metric, score)
            }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return lhs.0.created > rhs.0.created
            }
            .map(\.0)
    }

    /// Empty query → items unchanged. Group/tag-only hit keeps the whole group; metric hits keep matches only.
    static func gallery(items: [GalleryItem], query: String) -> [GalleryItem] {
        let needle = normalized(query)
        guard !needle.isEmpty else { return items }

        var result: [GalleryItem] = []
        for item in items {
            let groupHit = item.name.lowercased().contains(needle)
                || item.tags.lowercased().contains(needle)

            var scored: [(metric: Metric, score: Int, index: Int)] = []
            for (index, metric) in item.metrics.enumerated() {
                if let score = metricScore(metric, query: needle) {
                    scored.append((metric, score, index))
                } else if groupHit {
                    scored.append((metric, Score.group, index))
                }
            }
            guard !scored.isEmpty else { continue }
            scored.sort { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.index < rhs.index
            }
            result.append(
                GalleryItem(
                    name: item.name,
                    tags: item.tags,
                    metrics: scored.map(\.metric)
                )
            )
        }
        return result
    }

    /// Best score for a metric, or `nil` when nothing matches.
    static func metricScore(_ metric: Metric, query: String) -> Int? {
        let needle = normalized(query)
        guard !needle.isEmpty else { return nil }

        let title = metric.title.lowercased()
        if title == needle { return Score.exactTitle }
        if title.hasPrefix(needle) { return Score.titlePrefix }
        if title.contains(needle) { return Score.titleContains }
        if metric.measure.lowercased().contains(needle) { return Score.measure }
        if metric.description?.lowercased().contains(needle) == true
            || metric.author?.lowercased().contains(needle) == true {
            return Score.descriptionOrAuthor
        }
        return nil
    }

    private static func normalized(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
