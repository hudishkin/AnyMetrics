import VVSI
import AnyMetricsShared
import Foundation

extension RequestFormView {

    struct VState: StateProtocol {

        enum RequestStatus {
            case none, loading, success, error
        }

        var requestUrl: String = ""
        var httpMethodType: HTTPMethodType = .GET
        var resultKind: MetricResultKind = .content
        var typeMetric: TypeMetric = .json
        var schemaVersion: Int = RuntimeCapabilities.current.schemaVersion
        var legacyCSV = false
        var httpHeaders: [String: String] = [:]
        var requestBody: String = ""
        var timeout: Double?
        var refreshInterval: RefreshInterval = .bySystem
        var requestStatus: RequestStatus = .none
        var response: String = ""
        var responseImageData: Data?
        var errorMessage: String = ""
        var hasRequestError: Bool = false
        var canSetupResponse: Bool = false

        var completedAt: Date?
        var httpStatusOK: Bool?
        var isScalar = false

        var checksStatus: Bool { resultKind == .content && typeMetric == .checkStatus }
        var invalidHead: Bool { httpMethodType == .HEAD && !checksStatus }
        var canMakeRequest: Bool {
            requestUrl.isValidURL && !invalidHead && requestStatus != .loading
        }

        init(metric: Metric? = nil) {
            guard let metric else { return }
            requestUrl = metric.request?.url.absoluteString ?? ""
            httpMethodType = .init(rawValue: metric.request?.method ?? "") ?? .GET
            resultKind = metric.resultKind
            typeMetric = metric.type
            schemaVersion = metric.schemaVersion
            legacyCSV = metric.legacyCSV
            httpHeaders = metric.request?.headers ?? [:]
            requestBody = metric.request?.requestBody ?? ""
            timeout = metric.request?.timeout
            refreshInterval = RefreshInterval(from: metric.interval)
        }

        mutating func clearResponse() {
            response = ""
            responseImageData = nil
            httpStatusOK = nil
            completedAt = nil
            isScalar = false
            requestStatus = .none
            canSetupResponse = false
            errorMessage = ""
            hasRequestError = false
        }

        mutating func apply(_ action: VAction) {
            switch action {
            case .setRequestUrl(let value): requestUrl = value
            case .setHTTPMethodType(let value): httpMethodType = value
            case .setResultKind(let value): resultKind = value
            case .setTypeMetric(let value): typeMetric = value
            case .setRequestBody(let value): requestBody = value
            case .setRefreshInterval(let value):
                refreshInterval = value
                return
            case .addHeader(let name, let value):
                guard HeaderFields.isValid(name: name, value: value, existing: httpHeaders) else { return }
                httpHeaders[name] = value
            case .removeHeader(let name):
                httpHeaders.removeValue(forKey: name)
            case .editHeader(let old, let name, let value):
                guard HeaderFields.isValid(name: name, value: value, existing: httpHeaders, replacing: old) else { return }
                httpHeaders.removeValue(forKey: old)
                httpHeaders[name] = value
            case .applyBasis(let metric): self = Self(metric: metric)
            case .makeRequest: return
            }
            clearResponse()
        }
    }

    enum HeaderFields {
        static func hasConflict(_ name: String, in existing: [String: String], replacing old: String?) -> Bool {
            existing.keys.contains { $0 != old && $0.caseInsensitiveCompare(name) == .orderedSame }
        }

        static func isValid(name: String, value: String, existing: [String: String], replacing old: String? = nil) -> Bool {
            !name.isEmpty && name.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                    || "!#$%&'*+-.^_`|~".utf8.contains($0)
            } && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && value.rangeOfCharacter(from: .newlines) == nil
                && !hasConflict(name, in: existing, replacing: old)
        }
    }

    enum VAction: ActionProtocol {
        case setRequestUrl(String)
        case setHTTPMethodType(HTTPMethodType)
        case setResultKind(MetricResultKind)
        case setTypeMetric(TypeMetric)
        case setRequestBody(String)
        case setRefreshInterval(RefreshInterval)
        case addHeader(name: String, value: String)
        case removeHeader(name: String)
        case editHeader(oldName: String, newName: String, newValue: String)
        case applyBasis(Metric)
        case makeRequest
    }

    enum VNotification: NotificationProtocol {
        case requestCompleted
        case error(String)
    }
}
