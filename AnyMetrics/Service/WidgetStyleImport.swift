import Foundation
import UIKit
import AnyMetricsShared

enum WidgetStyleImport {

    enum ParseError: Error {
        case invalidJSON
    }

    static func load(from url: URL, session: URLSession = .shared) async throws -> WidgetAppearance {
        let data: Data
        do {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            data = try Data(contentsOf: url)
        }
        var appearance = try parse(data: data)
        var images: [WidgetImageRef: WidgetImageRef] = [:]
        for size in WidgetSizeKey.allCases {
            try Task.checkCancellation()
            var layout = appearance.appearance(for: size)
            guard case .image(let ref) = layout.background.fill else { continue }
            if images[ref] == nil {
                images[ref] = try await draftImage(ref, session: session)
            }
            if let image = images[ref] {
                layout.background.fill = .image(image)
                appearance.setAppearance(layout, for: size)
            }
        }
        appearance.presetId = WidgetAppearancePreset.custom.rawValue
        return appearance
    }

    /// Keep imports independent of the metric's files until the user saves the form.
    static func draftImage(_ ref: WidgetImageRef, session: URLSession = .shared) async throws -> WidgetImageRef {
        let data: Data
        switch ref {
        case .url(let raw):
            guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
                  let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
                  url.host?.isEmpty == false else { throw WidgetBackgroundStoreError.invalidURL }
            let request = URLRequest(url: url, timeoutInterval: WidgetBackgroundStore.urlDownloadTimeout)
            let (body, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode)
            else { throw WidgetBackgroundStoreError.downloadFailed }
            data = body
        case .base64(let raw):
            guard let decoded = Data(base64Encoded: raw, options: .ignoreUnknownCharacters)
            else { throw WidgetBackgroundStoreError.invalidBase64 }
            data = decoded
        case .file:
            // A path in an external JSON file does not grant access to local app data.
            throw WidgetBackgroundStoreError.imageUnavailableForExport
        }
        try Task.checkCancellation()
        guard let image = UIImage(data: data) else { throw WidgetBackgroundStoreError.encodingFailed }
        return try draftImage(image)
    }

    static func draftImage(_ image: UIImage) throws -> WidgetImageRef {
        .base64(try WidgetBackgroundStore.encodedImage(image).data.base64EncodedString())
    }

    private struct AppearanceWrapper: Decodable {
        let widgetAppearance: WidgetAppearance
    }

    /// Accepts bare `WidgetAppearance`, `{ "widgetAppearance": ... }`, metric JSON, or metric import envelope.
    static func parse(data: Data) throws -> WidgetAppearance {
        let decoder = JSONDecoder()

        if let appearance = try? decoder.decode(WidgetAppearance.self, from: data) {
            return appearance
        }

        if let wrapper = try? decoder.decode(AppearanceWrapper.self, from: data) {
            return wrapper.widgetAppearance
        }

        if let metric = try? decoder.decode(Metric.self, from: data),
           let appearance = appearance(from: metric) {
            return appearance
        }

        if let envelope = try? JsonMetricParser().parse(data: data),
           let metric = envelope.payload,
           let appearance = appearance(from: metric) {
            return appearance
        }

        throw ParseError.invalidJSON
    }

    private static func appearance(from metric: Metric) -> WidgetAppearance? {
        if let appearance = metric.widgetAppearance {
            return appearance
        }
        if let design = metric.widgetDesign {
            return .preset(design)
        }
        return nil
    }
}
