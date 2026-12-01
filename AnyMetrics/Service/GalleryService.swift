import Foundation
import Combine
import AnyMetricsShared

struct GalleryItem: Hashable, Codable {
    var name: String
    var tags: String
    var metrics: [Metric]

    enum CodingKeys: String, CodingKey {
        case name, tags, metrics
    }

    init(name: String, tags: String, metrics: [Metric]) {
        self.name = name
        self.tags = tags
        self.metrics = metrics
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        tags = (try? container.decodeIfPresent(String.self, forKey: .tags)) ?? ""
        metrics = (try? container.decodeIfPresent([Metric].self, forKey: .metrics)) ?? []
    }
}

typealias MetricGallery = [GalleryItem]

enum GalleryService {

    /// Loads the catalog from `GET /v1/gallery` on the selected API server.
    static func load(
        servers: APIServerStore = .shared,
        tokens: SessionTokenStoring = KeychainSessionStore(),
        transport: @escaping (URLRequest) async throws -> (Data, HTTPURLResponse) = APIClient.urlSession
    ) -> AnyPublisher<MetricGallery, Error> {
        let server = servers.current
        let client = APIClient(
            baseURL: server.baseURL,
            token: tokens.load(serverID: server.id)?.token,
            transport: transport
        )
        return load(client: client)
    }

    static func load(client: APIClient) -> AnyPublisher<MetricGallery, Error> {
        Future { promise in
            Task {
                do {
                    let response = try await client.gallery()
                    promise(.success(response.sections))
                } catch {
                    promise(.failure(error))
                }
            }
        }
        .eraseToAnyPublisher()
    }
}
