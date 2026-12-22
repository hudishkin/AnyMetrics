import Combine
import Foundation
import UIKit

public let DEFAULT_TIMEOUT: Double = 30
public let MAX_VALUE_LENGTH = 5

public enum FetcherError: Error {
    case httpError(statusCode: Int)
    case invalidData
    case parseFailed
}

public enum FetcherResult {
    case result(ParseResult)
    case error(Error)
    case none
}

public enum Fetcher {
    public static func makeRequest(for url: URL, method: String, headers: [String: String], timeout: Double, requestBody: String? = nil) -> URLRequest {
        var request = URLRequest(url: url)
        for (k, v) in headers {
            request.setValue(v, forHTTPHeaderField: k)
        }
        request.httpMethod = method
        request.timeoutInterval = timeout
        if let requestBody, !requestBody.isEmpty {
            request.httpBody = requestBody.data(using: .utf8)
        }
        return request
    }

    public static func fetch(for url: URL, method: String, headers: [String: String], timeout: Double, requestBody: String? = nil, completion: @escaping (Data?, Error?) -> Void) {
        let request = makeRequest(for: url, method: method, headers: headers, timeout: timeout, requestBody: requestBody)
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(nil, error)
                return
            }
            if let response = response as? HTTPURLResponse {
                if (200..<300).contains(response.statusCode) {
                    return completion(data, nil)
                }
                completion(nil, FetcherError.httpError(statusCode: response.statusCode))
                return
            }
            completion(nil, FetcherError.invalidData)
        }
        task.resume()
    }

    public static func fetch(for metric: Metric, completion: @escaping (FetcherResult) -> Void) {
        guard let requestData = metric.request else { return completion(.none) }
        let resolvedURL = DynamicURL.resolve(requestData.url)

        fetch(
            for: resolvedURL,
            method: requestData.method,
            headers: requestData.headers,
            timeout: metric.request?.timeout ?? DEFAULT_TIMEOUT,
            requestBody: requestData.requestBody) { data, error in
                if let error = error {
                    // checkStatus treats HTTP errors as Bad so history can record the flip.
                    // Network/timeouts stay transport failures and keep the previous status.
                    if metric.resultKind == .content, metric.type == .checkStatus, case FetcherError.httpError = error {
                        completion(.result(.status(false)))
                        return
                    }
                    completion(.error(error))
                    return
                }

                if metric.resultKind == .image {
                    guard let data, UIImage(data: data) != nil else {
                        completion(.error(FetcherError.invalidData))
                        return
                    }
                    completion(.result(.image(data)))
                    return
                }

                do {
                    let parser = MetricResponseParser(
                        type: metric.type,
                        formatter: metric.formatter ?? .default,
                        rules: metric.rules ?? .default,
                        pipeline: metric.pipeline)
                    let result = try parser.parse(data, url: resolvedURL)
                    completion(.result(result))
                } catch {
                    completion(.error(FetcherError.parseFailed))
                }
            }
    }

    public static func fetch(for url: URL, method: String, headers: [String: String], timeout: Double, requestBody: String? = nil) -> Future<Data, Error> {
        Future { promise in
            fetch(for: url, method: method, headers: headers, timeout: timeout, requestBody: requestBody) { data, error in
                if let error = error {
                    return promise(.failure(error))
                }
                if let data = data {
                    return promise(.success(data))
                }
                promise(.failure(FetcherError.invalidData))
            }
        }
    }

    public static func fetch(
        for url: URL,
        method: String,
        headers: [String: String],
        timeout: Double,
        requestBody: String? = nil,
        responseType: TypeMetric,
        rules: ParseRules,
        formatter: MetricValueFormatter
    ) -> Future<FetcherResult, Never> {
        Future { promise in
            fetch(for: url, method: method, headers: headers, timeout: timeout, requestBody: requestBody) { data, error in
                if let error = error {
                    return promise(.success(.error(error)))
                }

                guard let data = data else {
                    promise(.success(.error(FetcherError.invalidData)))
                    return
                }

                do {
                    let parser = MetricResponseParser(
                        type: responseType,
                        formatter: formatter,
                        rules: rules)
                    let result = try parser.parse(data, url: url)
                    promise(.success(.result(result)))
                } catch {
                    promise(.success(.error(FetcherError.parseFailed)))
                }
            }
        }
    }

    public static func updateMetric(metric: Metric, completion: @escaping (Metric) -> Void) {
        var newMetric = metric
        Self.fetch(for: metric) { result in
            switch result {
            case .result(let value):
                newMetric.apply(parseResult: value)
            case .error:
                newMetric.markRefreshFailed()
            case .none:
                break
            }
            completion(newMetric)
        }
    }

    public static func fetch(for metric: Metric) -> Future<FetcherResult, Never> {
        Future { promise in
            Self.fetch(for: metric) { result in
                promise(.success(result))
            }
        }
    }
}
