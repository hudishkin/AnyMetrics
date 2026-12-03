import Foundation
import UIKit

/// Stores metric image results in the App Group container.
public final class MetricResultImageStore: @unchecked Sendable {
    public static let shared = MetricResultImageStore()

    public static let directoryName = "metric-results"
    public static let maxPixelDimension: CGFloat = 800

    private let fileManager: FileManager
    private let groupIdentifier: String
    private let overrideDirectoryURL: URL?
    private let cacheLock = NSLock()
    private let imageCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 48
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()
    private var cachedKeys = Set<String>()

    public init(
        fileManager: FileManager = .default,
        groupIdentifier: String = AppConfig.group,
        directoryURL: URL? = nil
    ) {
        self.fileManager = fileManager
        self.groupIdentifier = groupIdentifier
        self.overrideDirectoryURL = directoryURL
    }

    public var directoryURL: URL? {
        if let overrideDirectoryURL {
            if !fileManager.fileExists(atPath: overrideDirectoryURL.path) {
                try? fileManager.createDirectory(at: overrideDirectoryURL, withIntermediateDirectories: true)
            }
            return overrideDirectoryURL
        }
        guard let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier) else {
            return nil
        }
        let url = container.appendingPathComponent(Self.directoryName, isDirectory: true)
        if !fileManager.fileExists(atPath: url.path) {
            try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    public func fileURL(relativePath: String) -> URL? {
        directoryURL?.appendingPathComponent(relativePath)
    }

    public func loadImage(relativePath: String) -> UIImage? {
        let key = relativePath as NSString
        cacheLock.lock()
        if let cached = imageCache.object(forKey: key) {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        guard let data = loadData(relativePath: relativePath),
              let image = UIImage(data: data) else { return nil }
        storeInCache(image, relativePath: relativePath)
        return image
    }

    /// Decode into the memory cache without returning the image (history swipe prefetch).
    public func prefetchImages(relativePaths: [String]) {
        for path in relativePaths where !path.isEmpty {
            _ = loadImage(relativePath: path)
        }
    }

    public func loadData(relativePath: String) -> Data? {
        guard let url = fileURL(relativePath: relativePath) else { return nil }
        return try? Data(contentsOf: url)
    }

    /// Validates, compresses, and writes image data; returns relative path.
    @discardableResult
    public func save(data: Data, metricId: UUID) throws -> String {
        guard let image = UIImage(data: data) else {
            throw MetricResultImageStoreError.invalidImageData
        }
        return try save(image: image, metricId: metricId)
    }

    @discardableResult
    public func save(image: UIImage, metricId: UUID) throws -> String {
        let encoded = try WidgetBackgroundStore.encodedImage(image)
        guard let directory = directoryURL else {
            throw MetricResultImageStoreError.containerUnavailable
        }
        // Drop stale sibling extensions.
        delete(relativePath: "\(metricId.uuidString).jpg")
        delete(relativePath: "\(metricId.uuidString).png")
        let relative = "\(metricId.uuidString).\(encoded.fileExtension)"
        let url = directory.appendingPathComponent(relative)
        try encoded.data.write(to: url, options: .atomic)
        storeInCache(image, relativePath: relative)
        return relative
    }

    /// Point-in-time copy for history. Does not replace the live `{metricId}.jpg/png` file.
    @discardableResult
    public func saveHistoryCopy(data: Data, metricId: UUID, at: Date) throws -> String {
        guard let image = UIImage(data: data) else {
            throw MetricResultImageStoreError.invalidImageData
        }
        let encoded = try WidgetBackgroundStore.encodedImage(image)
        guard let directory = directoryURL else {
            throw MetricResultImageStoreError.containerUnavailable
        }
        let stamp = Int(at.timeIntervalSince1970)
        var relative = "\(metricId.uuidString)-h-\(stamp).\(encoded.fileExtension)"
        var url = directory.appendingPathComponent(relative)
        if fileManager.fileExists(atPath: url.path) {
            relative = "\(metricId.uuidString)-h-\(stamp)-\(UUID().uuidString.prefix(8)).\(encoded.fileExtension)"
            url = directory.appendingPathComponent(relative)
        }
        try encoded.data.write(to: url, options: .atomic)
        storeInCache(image, relativePath: relative)
        return relative
    }

    public func delete(relativePath: String) {
        removeFromCache(relativePath)
        guard let url = fileURL(relativePath: relativePath) else { return }
        try? fileManager.removeItem(at: url)
    }

    public func deleteAll(for metricId: UUID) {
        guard let directory = directoryURL,
              let files = try? fileManager.contentsOfDirectory(atPath: directory.path)
        else { return }
        let prefix = metricId.uuidString
        for name in files where name.hasPrefix(prefix) {
            removeFromCache(name)
            try? fileManager.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    private func storeInCache(_ image: UIImage, relativePath: String) {
        let key = relativePath as NSString
        let cost: Int
        if let cgImage = image.cgImage {
            cost = cgImage.bytesPerRow * cgImage.height
        } else {
            cost = 0
        }
        cacheLock.lock()
        imageCache.setObject(image, forKey: key, cost: cost)
        cachedKeys.insert(relativePath)
        cacheLock.unlock()
    }

    private func removeFromCache(_ relativePath: String) {
        cacheLock.lock()
        imageCache.removeObject(forKey: relativePath as NSString)
        cachedKeys.remove(relativePath)
        cacheLock.unlock()
    }
}

public enum MetricResultImageStoreError: Error {
    case containerUnavailable
    case encodingFailed
    case invalidImageData
}
