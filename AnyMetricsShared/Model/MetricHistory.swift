import Foundation

public struct MetricHistorySample: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case content
        case status
        case image
    }

    public static let statusGood = "good"
    public static let statusBad = "bad"

    public let at: Date
    public let kind: Kind
    /// Content text, `statusGood` / `statusBad`, or the image request URL.
    public let value: String
    /// App Group relative path under metric-results for a frozen image snapshot.
    public let imagePath: String?
    /// Captured with the reading so a later locale change cannot reinterpret it.
    public let numericValue: Double?

    public var id: String {
        "\(at.timeIntervalSinceReferenceDate)-\(kind.rawValue)-\(value)-\(imagePath ?? "")"
    }

    public init(at: Date, kind: Kind, value: String, imagePath: String? = nil, numericValue: Double? = nil) {
        self.at = at
        self.kind = kind
        self.value = value
        self.imagePath = imagePath
        self.numericValue = numericValue?.isFinite == true ? numericValue : nil
    }

    public var imageURL: URL? {
        guard kind == .image else { return nil }
        return URL(string: value)
    }

    /// Widget snapshot for this point. Prefer frozen `imagePath` over the live metric file.
    public func previewMetric(from metric: Metric) -> Metric {
        var copy = metric
        copy.refreshFailed = false
        copy.updated = at
        switch kind {
        case .content:
            copy.result = value
            copy.resultWithError = false
        case .status:
            copy.result = ""
            copy.resultWithError = value == Self.statusBad
        case .image:
            copy.resultImagePath = imagePath
        }
        return copy
    }

    /// Text placed on the pasteboard. Status tokens become the labels the user sees.
    public func copyText(goodLabel: String, badLabel: String) -> String? {
        switch kind {
        case .image:
            return nil
        case .content:
            return value
        case .status:
            return value == Self.statusBad ? badLabel : goodLabel
        }
    }
}

public struct MetricHistoryDay: Equatable, Identifiable, Sendable {
    public let start: Date
    /// Oldest first.
    public let samples: [MetricHistorySample]

    public var id: TimeInterval { start.timeIntervalSinceReferenceDate }
}

/// Lightweight day chip for the history UI — no sample payloads.
public struct MetricHistoryDaySummary: Equatable, Identifiable, Sendable {
    public let start: Date
    public let sampleCount: Int

    public var id: TimeInterval { start.timeIntervalSinceReferenceDate }
    public var isEmpty: Bool { sampleCount == 0 }

    public init(start: Date, sampleCount: Int) {
        self.start = start
        self.sampleCount = sampleCount
    }
}

public final class MetricHistoryStore: @unchecked Sendable {
    public static let defaultRetentionDays = MetricHistoryRetentionStore.freeDays

    private let directoryURL: URL
    private let fileManager: FileManager
    private let results: MetricResultImageStore
    private let retention: MetricHistoryRetentionStore
    /// When set (tests), every metric uses this fixed calendar window.
    private let forcedRetentionDays: Int?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    /// Avoids re-reading/decoding the same metric JSON on every per-day page load.
    private let cacheLock = NSLock()
    private var samplesCache: [UUID: [MetricHistorySample]] = [:]

    public init(
        directoryURL: URL,
        fileManager: FileManager = .default,
        results: MetricResultImageStore = .shared,
        retention: MetricHistoryRetentionStore = .shared,
        forcedRetentionDays: Int? = nil
    ) {
        self.directoryURL = directoryURL
        self.fileManager = fileManager
        self.results = results
        self.retention = retention
        self.forcedRetentionDays = forcedRetentionDays.map { max($0, 1) }
    }

    /// Test helper that pins one retention window for all metrics.
    public convenience init(
        retentionDays: Int,
        directoryURL: URL,
        fileManager: FileManager = .default,
        results: MetricResultImageStore = .shared
    ) {
        self.init(
            directoryURL: directoryURL,
            fileManager: fileManager,
            results: results,
            forcedRetentionDays: max(retentionDays, 1)
        )
    }

    public convenience init(
        fileManager: FileManager = .default,
        groupIdentifier: String = AppConfig.group,
        results: MetricResultImageStore = .shared,
        retention: MetricHistoryRetentionStore = .shared
    ) {
        let url: URL
        if let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier) {
            url = container.appendingPathComponent("metric-history", isDirectory: true)
        } else {
            url = fileManager.temporaryDirectory.appendingPathComponent("metric-history-\(UUID().uuidString)", isDirectory: true)
        }
        self.init(directoryURL: url, fileManager: fileManager, results: results, retention: retention)
    }

    /// Only completed measurements can be recorded. An image also needs a saved result.
    public static func snapshot(of metric: Metric) -> MetricHistorySample? {
        guard !metric.refreshFailed, let at = metric.updated else { return nil }
        if metric.resultKind == .image {
            guard metric.resultImagePath?.isEmpty == false,
                  let url = metric.request?.url.absoluteString, !url.isEmpty else { return nil }
            return MetricHistorySample(at: at, kind: .image, value: url)
        }
        if metric.type == .checkStatus || (metric.rules?.type ?? .none) != .none {
            let token = metric.resultWithError ? MetricHistorySample.statusBad : MetricHistorySample.statusGood
            return MetricHistorySample(at: at, kind: .status, value: token)
        }
        guard !metric.result.isEmpty else { return nil }
        let number: Double?
        if metric.formatter?.format == .currency, MetricAnalytics.parseNumber(metric.result) != nil {
            let formatter = NumberFormatter()
            formatter.numberStyle = .decimal
            number = formatter.number(from: metric.result.trimmingCharacters(in: .whitespacesAndNewlines))?.doubleValue
        } else {
            number = Double(metric.result)
        }
        return MetricHistorySample(at: at, kind: .content, value: metric.result, numericValue: number)
    }

    /// Request, format, rules, type, or result kind changed, so old points describe a different metric.
    /// Form saves normalize nil timeout/length/rules into defaults — those alone must not wipe history.
    public static func shouldReset(existing: Metric, incoming: Metric) -> Bool {
        existing.type != incoming.type
            || existing.resultKind != incoming.resultKind
            || existing.valueKind != incoming.valueKind
            || existing.schemaVersion != incoming.schemaVersion
            || existing.legacyCSV != incoming.legacyCSV
            || existing.pipeline != incoming.pipeline
            || !sameRequest(existing.request, incoming.request)
            || !sameRules(existing.rules, incoming.rules)
            || !sameFormatter(existing.formatter, incoming.formatter)
    }

    private static func sameRequest(_ lhs: RequestData?, _ rhs: RequestData?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            return true
        case (nil, _), (_, nil):
            return false
        case let (left?, right?):
            return left.url == right.url
                && left.method == right.method
                && left.headers == right.headers
                && normalizedText(left.requestBody) == normalizedText(right.requestBody)
        }
    }

    private static func sameRules(_ lhs: ParseRules?, _ rhs: ParseRules?) -> Bool {
        let left = lhs ?? .default
        let right = rhs ?? .default
        return normalizedText(left.parseRules) == normalizedText(right.parseRules)
            && left.record == right.record && left.textPart == right.textPart
            && left.type == right.type
            && normalizedText(left.value) == normalizedText(right.value)
            && left.caseSensitive == right.caseSensitive
    }

    private static func sameFormatter(_ lhs: MetricValueFormatter?, _ rhs: MetricValueFormatter?) -> Bool {
        let left = lhs ?? .default
        let right = rhs ?? .default
        return left.format == right.format
            && (left.length ?? 0) == (right.length ?? 0)
            && left.fraction == right.fraction
    }

    private static func normalizedText(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    /// `retentionDays == nil` keeps every sample (unlimited).
    public static func pruned(
        _ samples: [MetricHistorySample],
        retentionDays: Int?,
        now: Date,
        calendar: Calendar = .current
    ) -> [MetricHistorySample] {
        let sorted = samples.sorted { $0.at < $1.at }
        guard let retentionDays else { return sorted }
        let days = max(retentionDays, 1)
        let today = calendar.startOfDay(for: now)
        guard let cutoff = calendar.date(byAdding: .day, value: -(days - 1), to: today) else {
            return sorted
        }
        return sorted.filter { $0.at >= cutoff }
    }

    /// Calendar cutoff for a metric, or `nil` when unlimited / forced-unlimited.
    public func limitDays(for metricId: UUID) -> Int? {
        if let forcedRetentionDays { return forcedRetentionDays }
        return retention.limitDays(for: metricId)
    }

    /// Re-reads and prunes after the user changes retention settings.
    public func reapplyRetention(
        for metricIds: [UUID],
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        for id in Set(metricIds) {
            invalidateCache(for: id)
            _ = load(id, now: now, calendar: calendar)
        }
    }

    /// Appends a point when the value differs from the last one, or the same value appears on a new day.
    /// Same value on the same calendar day is skipped so refreshes do not duplicate.
    /// Image points copy the current result file so stable URLs still show the day they were fetched.
    public func recordIfChanged(
        _ metric: Metric,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        guard let snapshot = Self.snapshot(of: metric) else { return }
        appendIfChanged(snapshot, metric: metric, now: now, calendar: calendar)
    }

    /// Backfill libraries that predate history. An existing empty file represents
    /// cleared or expired history and must stay empty until the next measurement.
    public func seedCurrentValue(
        _ metric: Metric,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        invalidateCache(for: metric.id)
        guard !fileManager.fileExists(atPath: fileURL(metric.id).path) else { return }
        var copy = metric
        copy.refreshFailed = false
        recordIfChanged(copy, now: now, calendar: calendar)
    }

    private func appendIfChanged(
        _ snapshot: MetricHistorySample,
        metric: Metric,
        now: Date,
        calendar: Calendar
    ) {
        let limit = limitDays(for: metric.id)
        update(metric.id) { samples in
            let previousPaths = Set(samples.compactMap(\.imagePath))
            samples = Self.pruned(samples, retentionDays: limit, now: now, calendar: calendar)
            if let last = samples.last,
               last.kind == snapshot.kind,
               last.value == snapshot.value,
               calendar.isDate(last.at, inSameDayAs: snapshot.at) {
                // Same URL the same day still needs a fresh freeze when the live
                // result file changed — otherwise Today drifts from the dashboard.
                if snapshot.kind == .image {
                    refreshLastImageSnapshotIfNeeded(
                        samples: &samples,
                        snapshot: snapshot,
                        metric: metric
                    )
                }
                deleteOrphanedImages(previous: previousPaths, current: samples)
                return
            }
            var toStore = snapshot
            if snapshot.kind == .image {
                guard let frozen = attachImageSnapshot(snapshot, from: metric) else {
                    deleteOrphanedImages(previous: previousPaths, current: samples)
                    return
                }
                toStore = frozen
            }
            samples.append(toStore)
            samples = Self.pruned(samples, retentionDays: limit, now: now, calendar: calendar)
            deleteOrphanedImages(previous: previousPaths.union(Set([toStore.imagePath].compactMap { $0 })), current: samples)
        }
    }

    /// When the request URL is unchanged but dashboard bytes moved, replace today's freeze.
    private func refreshLastImageSnapshotIfNeeded(
        samples: inout [MetricHistorySample],
        snapshot: MetricHistorySample,
        metric: Metric
    ) {
        guard !samples.isEmpty else { return }
        let lastIndex = samples.count - 1
        let last = samples[lastIndex]
        guard let livePath = metric.resultImagePath,
              let liveData = results.loadData(relativePath: livePath)
        else { return }

        if let existingPath = last.imagePath,
           let existingData = results.loadData(relativePath: existingPath),
           existingData == liveData {
            return
        }

        guard let saved = try? results.saveHistoryCopy(
            data: liveData,
            metricId: metric.id,
            at: last.at
        ) else { return }

        samples[lastIndex] = MetricHistorySample(
            at: last.at,
            kind: .image,
            value: snapshot.value,
            imagePath: saved
        )
    }

    private func attachImageSnapshot(_ sample: MetricHistorySample, from metric: Metric) -> MetricHistorySample? {
        guard let path = metric.resultImagePath,
              let data = results.loadData(relativePath: path),
              let saved = try? results.saveHistoryCopy(data: data, metricId: metric.id, at: sample.at)
        else {
            return nil
        }
        return MetricHistorySample(at: sample.at, kind: .image, value: sample.value, imagePath: saved)
    }

    private func deleteOrphanedImages(previous: Set<String>, current: [MetricHistorySample]) {
        let kept = Set(current.compactMap(\.imagePath))
        for path in previous.subtracting(kept) {
            results.delete(relativePath: path)
        }
    }

    /// Calendar day chips ending today, oldest first. Counts only — no sample payloads.
    public func daySummaries(
        for metricId: UUID,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [MetricHistoryDaySummary] {
        let buckets = dayBuckets(for: metricId, now: now, calendar: calendar)
        return buckets.map { MetricHistoryDaySummary(start: $0.start, sampleCount: $0.samples.count) }
    }

    /// Points for one calendar day, oldest first.
    public func samples(
        for metricId: UUID,
        on dayStart: Date,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [MetricHistorySample] {
        let day = calendar.startOfDay(for: dayStart)
        return load(metricId, now: now, calendar: calendar).filter { calendar.isDate($0.at, inSameDayAs: day) }
    }

    /// One-pass load for a chunk of day indexes → samples (oldest first within each day).
    /// `days` maps day index → calendar day start.
    public func samplesByDayIndex(
        for metricId: UUID,
        days: [Int: Date],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [Int: [MetricHistorySample]] {
        guard !days.isEmpty else { return [:] }
        var startToIndex: [TimeInterval: Int] = [:]
        var result: [Int: [MetricHistorySample]] = [:]
        for (index, start) in days {
            let day = calendar.startOfDay(for: start)
            startToIndex[day.timeIntervalSinceReferenceDate] = index
            result[index] = []
        }
        for sample in load(metricId, now: now, calendar: calendar) {
            let day = calendar.startOfDay(for: sample.at)
            guard let index = startToIndex[day.timeIntervalSinceReferenceDate] else { continue }
            result[index, default: []].append(sample)
        }
        return result
    }

    /// Full day payloads. Prefer `daySummaries` + `samples(on:)` in UI to limit memory.
    public func days(
        for metricId: UUID,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [MetricHistoryDay] {
        dayBuckets(for: metricId, now: now, calendar: calendar).map {
            MetricHistoryDay(start: $0.start, samples: $0.samples)
        }
    }

    private func displayWindowDays(
        for metricId: UUID,
        samples: [MetricHistorySample],
        now: Date,
        calendar: Calendar
    ) -> Int {
        if let limit = limitDays(for: metricId) {
            return max(limit, 1)
        }
        guard let oldest = samples.first?.at else { return 1 }
        let start = calendar.startOfDay(for: oldest)
        let today = calendar.startOfDay(for: now)
        let span = calendar.dateComponents([.day], from: start, to: today).day ?? 0
        return min(max(span + 1, 1), MetricHistoryRetentionStore.unlimitedDisplayCap)
    }

    /// One pass: window of calendar days with samples bucketed by offset.
    private func dayBuckets(
        for metricId: UUID,
        now: Date,
        calendar: Calendar
    ) -> [(start: Date, samples: [MetricHistorySample])] {
        let all = load(metricId, now: now, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        let window = displayWindowDays(for: metricId, samples: all, now: now, calendar: calendar)
        guard window > 0,
              let oldestStart = calendar.date(byAdding: .day, value: -(window - 1), to: today)
        else { return [] }

        var buckets: [[MetricHistorySample]] = Array(repeating: [], count: window)
        for sample in all {
            let day = calendar.startOfDay(for: sample.at)
            let offset = calendar.dateComponents([.day], from: oldestStart, to: day).day ?? -1
            guard offset >= 0, offset < window else { continue }
            buckets[offset].append(sample)
        }

        return (0..<window).map { offset in
            let start = calendar.date(byAdding: .day, value: offset, to: oldestStart) ?? oldestStart
            return (start, buckets[offset])
        }
    }

    public func clear(id: UUID) {
        update(id) { samples in
            deleteOrphanedImages(previous: Set(samples.compactMap(\.imagePath)), current: [])
            samples.removeAll()
        }
    }

    public func remove(id: UUID) {
        let samples = read(fileURL(id))
        for path in samples.compactMap(\.imagePath) {
            results.delete(relativePath: path)
        }
        try? fileManager.removeItem(at: fileURL(id))
        invalidateCache(for: id)
        if forcedRetentionDays == nil {
            retention.removeOverride(for: id)
        }
    }

    private func load(_ id: UUID, now: Date, calendar: Calendar) -> [MetricHistorySample] {
        cacheLock.lock()
        if let cached = samplesCache[id] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let raw = read(fileURL(id))
        let kept = Self.pruned(raw, retentionDays: limitDays(for: id), now: now, calendar: calendar)
        if kept.count != raw.count {
            deleteOrphanedImages(previous: Set(raw.compactMap(\.imagePath)), current: kept)
            write(kept, to: fileURL(id))
        }
        cacheLock.lock()
        samplesCache[id] = kept
        cacheLock.unlock()
        return kept
    }

    /// Read changes written by another store (including the widget extension).
    public func invalidateCache(for id: UUID) {
        cacheLock.lock()
        samplesCache[id] = nil
        cacheLock.unlock()
    }

    private func update(_ id: UUID, _ body: (inout [MetricHistorySample]) -> Void) {
        try? fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let url = fileURL(id)
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &coordinationError) { writeURL in
            self.apply(body, at: writeURL)
        }
        if coordinationError != nil {
            apply(body, at: url)
        }
        invalidateCache(for: id)
    }

    private func apply(_ body: (inout [MetricHistorySample]) -> Void, at url: URL) {
        var samples = read(url)
        body(&samples)
        write(samples, to: url)
    }

    private func read(_ url: URL) -> [MetricHistorySample] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? decoder.decode([MetricHistorySample].self, from: data)) ?? []
    }

    private func write(_ samples: [MetricHistorySample], to url: URL) {
        guard let data = try? encoder.encode(samples) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func fileURL(_ id: UUID) -> URL {
        directoryURL.appendingPathComponent("\(id.uuidString).json")
    }
}
