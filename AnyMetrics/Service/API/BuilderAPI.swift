import Foundation
import AnyMetricsShared

/// Wire types for the AnyMetrics AI Builder API.
enum BuilderAPI {

    struct Failure: Codable, Equatable {
        var code: String?
        var message: String
        var balance: Int?
        var required: Int?
        var refundedCredits: Int?
    }

    enum ClientError: Error, Equatable {
        case missingSession
        case status(Int, Failure?)
        case transport(URLError)
        case invalidResponse

        var isUnauthorized: Bool {
            switch self {
            case .missingSession:
                return true
            case .status(401, _):
                return true
            default:
                return false
            }
        }

        var failure: Failure? {
            if case .status(_, let failure) = self {
                return failure
            }
            return nil
        }
    }

    struct Health: Decodable, Equatable {
        enum Status: String, Decodable, Equatable {
            case ok
        }

        var status: Status
    }

    enum SignInProvider: String, Decodable, Equatable {
        case apple, google, github
    }

    struct AuthProviders: Decodable, Equatable {
        var providers: [SignInProvider]
    }

    struct User: Decodable, Equatable {
        var id: UUID
        var email: String?
        var name: String?
    }

    /// Pro subscription on the account. Independent of credit purchases (`paid` / `balance`).
    struct Subscription: Decodable, Equatable {
        enum Status: String, Decodable, Equatable {
            case none, active, grace, expired, revoked
        }

        var status: Status
        var provider: String?
        var productId: String?
        var currentPeriodEnd: Date?
        var graceEndsAt: Date?
        var autoRenewing: Bool?
        /// True while active or in grace. Unlocks Pro gallery cards.
        var pro: Bool

        static let none = Subscription(
            status: .none,
            provider: nil,
            productId: nil,
            currentPeriodEnd: nil,
            graceEndsAt: nil,
            autoRenewing: nil,
            pro: false
        )
    }

    struct Account: Decodable, Equatable {
        var user: User
        var balance: Int
        var paid: Bool
        var subscription: Subscription

        private enum CodingKeys: String, CodingKey {
            case user, balance, paid, subscription
        }

        init(user: User, balance: Int, paid: Bool, subscription: Subscription = .none) {
            self.user = user
            self.balance = balance
            self.paid = paid
            self.subscription = subscription
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            user = try container.decode(User.self, forKey: .user)
            balance = try container.decode(Int.self, forKey: .balance)
            paid = try container.decode(Bool.self, forKey: .paid)
            subscription = try container.decodeIfPresent(Subscription.self, forKey: .subscription) ?? .none
        }
    }

    struct Session: Decodable, Equatable {
        var token: String
        var user: User
        var balance: Int
        var paid: Bool
        var subscription: Subscription

        private enum CodingKeys: String, CodingKey {
            case token, user, balance, paid, subscription
        }

        var account: Account {
            Account(user: user, balance: balance, paid: paid, subscription: subscription)
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            token = try container.decode(String.self, forKey: .token)
            user = try container.decode(User.self, forKey: .user)
            balance = try container.decode(Int.self, forKey: .balance)
            paid = try container.decode(Bool.self, forKey: .paid)
            subscription = try container.decodeIfPresent(Subscription.self, forKey: .subscription) ?? .none
        }
    }

    struct Billing: Decodable, Equatable {
        var balance: Int
        var paid: Bool
        var subscription: Subscription

        private enum CodingKeys: String, CodingKey {
            case balance, paid, subscription
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            balance = try container.decode(Int.self, forKey: .balance)
            paid = try container.decode(Bool.self, forKey: .paid)
            subscription = try container.decodeIfPresent(Subscription.self, forKey: .subscription) ?? .none
        }
    }

    /// `GET /v1/gallery` body. Free sections are in `groups`; bundled Pro is optional `pro`.
    struct Gallery: Decodable, Equatable {
        var groups: [GalleryItem]
        var pro: GalleryItem?

        /// Pro block first when present, then free groups.
        var sections: [GalleryItem] {
            guard let pro, !pro.metrics.isEmpty else { return groups }
            return [pro] + groups
        }
    }

    struct AppleSignIn: Encodable, Equatable {
        var identityToken: String
        var nonce: String? = nil
        var name: String? = nil
    }

    struct GoogleSignIn: Encodable, Equatable {
        var idToken: String
    }

    struct GitHubSignIn: Encodable, Equatable {
        var code: String
        var redirectUri: String? = nil
    }

    struct AppleTransaction: Encodable, Equatable {
        var signedTransaction: String
    }

    struct AppleTransactionResult: Decodable, Equatable {
        var balance: Int
        var credited: Int
        var duplicate: Bool
        var productId: String
        var transactionId: String
        /// Present when the product is a Pro subscription.
        var subscription: Subscription?
    }

    struct PushDeviceRequest: Encodable, Equatable {
        var token: String
        var platform: Platform? = .ios
        var locale: String? = nil
        /// `true` for development/sandbox APNs; `false` for TestFlight and App Store.
        var sandbox: Bool

        enum Platform: String, Encodable, Equatable {
            case ios
        }
    }

    struct PushTokenRequest: Encodable, Equatable {
        var token: String
    }

    struct PushDevice: Decodable, Equatable {
        var registered: Bool
        var userId: UUID?
    }

    /// APNs alert body. Not an HTTP response — delivered in the notification `userInfo`.
    struct PushPayload: Decodable, Equatable {
        enum Kind: String, Decodable, Equatable {
            case metricFound = "metric_found"
            case metricError = "metric_error"
            case metricQuestion = "metric_question"
            case balanceToppedUp = "balance_topped_up"
            case subscriptionUpdated = "subscription_updated"
            /// Server added a kind this build does not know yet.
            case unknown

            init(from decoder: Decoder) throws {
                let raw = try decoder.singleValueContainer().decode(String.self)
                self = Kind(rawValue: raw) ?? .unknown
            }
        }

        var kind: Kind
        var jobId: UUID?
        var status: JobStatus?
        var code: String?
        var balance: Int?
        var credited: Int?
        var pro: Bool?
    }

    struct GenerateRequest: Encodable, Equatable {
        var prompt: String
        var locale: String? = nil
        var sourceUrl: String? = nil
        /// Existing metric to update. Pins `request.url` and applies `prompt` to the same source.
        /// When set, `sourceUrl` must match that URL or be omitted.
        var sourceMetric: MetricInput? = nil
        /// Client runtime capabilities (schemaVersion 2 + transforms/formats).
        var capabilities: RuntimeCapabilities? = RuntimeCapabilities.current
    }

    struct AnswerRequest: Encodable, Equatable {
        var text: String
    }

    enum JobStatus: String, Codable, Equatable {
        case queued
        case running
        case needsInput = "needs_input"
        case completed
        case failed
        case cancelled

        /// Poll until the job pauses for an answer or reaches a final status.
        var isPolling: Bool {
            switch self {
            case .queued, .running:
                return true
            case .needsInput, .completed, .failed, .cancelled:
                return false
            }
        }
    }

    struct AcceptedJob: Decodable, Equatable {
        var jobId: UUID
        var status: JobStatus
    }

    struct JobList: Decodable, Equatable {
        var jobs: [JobSummary]
    }

    struct JobSummary: Decodable, Equatable {
        var jobId: UUID
        var status: JobStatus
        var prompt: String
        var createdAt: Date
        var question: Question?
        /// Present and true when the job was started with `test=1`.
        var simulation: Bool?
    }

    struct CancelledJob: Decodable, Equatable {
        var jobId: UUID
        var status: JobStatus
    }

    /// Source preview for a grounded clarify option. Match `option` to `Question.options`.
    struct QuestionOptionPreview: Codable, Equatable {
        /// Exact value from `Question.options` this preview belongs to.
        var option: String
        /// Public HTTPS URL for that option (open before answering).
        var url: String
        /// Short untrusted excerpt from search; render as plain text only.
        var snippet: String?
    }

    struct Question: Codable, Equatable {
        var text: String
        /// Choices to render as buttons. Empty means free text only.
        var options: [String]
        /// When true, the user may type an answer that is not in `options`.
        var allowsFreeText: Bool
        /// When present, one entry per option that maps to a concrete source URL.
        /// Choices like "Other / keep looking" are omitted.
        var optionPreviews: [QuestionOptionPreview]?

        init(
            text: String,
            options: [String] = [],
            allowsFreeText: Bool,
            optionPreviews: [QuestionOptionPreview]? = nil
        ) {
            self.text = text
            self.options = options
            self.allowsFreeText = allowsFreeText
            self.optionPreviews = optionPreviews
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            text = try container.decode(String.self, forKey: .text)
            // Older payloads omitted `options`; treat that as free text only.
            options = try container.decodeIfPresent([String].self, forKey: .options) ?? []
            allowsFreeText = try container.decode(Bool.self, forKey: .allowsFreeText)
            optionPreviews = try container.decodeIfPresent(
                [QuestionOptionPreview].self,
                forKey: .optionPreviews
            )
        }

        func preview(for option: String) -> QuestionOptionPreview? {
            optionPreviews?.first { $0.option == option }
        }
    }

    struct DialogTurn: Codable, Equatable {
        var question: Question
        var askedAt: Date
        var answer: String?
        var answeredAt: Date?
    }

    struct Job: Codable, Equatable {
        var jobId: UUID
        var status: JobStatus
        var prompt: String
        var createdAt: Date
        /// Questions this job asked, oldest first. An answer is present only after it was sent.
        var dialog: [DialogTurn]
        var question: Question?
        var error: Failure?
        var requirement: UserRequirement?
        var draft: DraftMetric?
        var result: GenerateResult?
        var alternative: MetricAlternative?
        /// Present and true when the job was started with `test=1`.
        var simulation: Bool?
    }

    struct GenerateResult: Codable, Equatable {
        var metric: GeneratedMetric
        var validation: Validation
        var source: MetricSource
        /// Empty means a plain CSV was verified. Omitted when its layout is unknown.
        var requiredCsvFeatures: [String]? = nil
    }

    struct MetricSource: Codable, Equatable {
        enum Kind: String, Codable, Equatable {
            case publicAPI = "public_api"
            case gallery
        }

        var kind: Kind
        var name: String?
        var url: String
        var website: String?
    }

    struct MetricAlternative: Codable, Equatable {
        var reason: String
        var metric: GeneratedMetric
        var requirement: UserRequirement
    }

    struct DraftMetric: Codable, Equatable {
        var metric: GeneratedMetric
        var validated: Bool
    }

    struct UserRequirement: Codable, Equatable {
        enum Kind: String, Codable, Equatable {
            case apiKey = "api_key"
            case account
            case other
        }

        var kind: Kind
        var text: String
        var url: String?
    }

    struct GeneratedMetric: Codable, Equatable {
        enum Kind: String, Codable, Equatable {
            case json, web, checkStatus, csv, rss, atom, xml
        }

        enum ResultKind: String, Codable, Equatable {
            case content, image
        }

        var id: String
        var title: String
        var measure: String
        var type: Kind
        var resultKind: ResultKind
        var interval: Int
        var request: GeneratedRequest
        var formatter: Formatter
        var rules: Rules
        var schemaVersion: Int? = nil
        var pipeline: TransformPipeline? = nil
        var author: String?
        var description: String?
        var website: String?
    }

    struct GeneratedRequest: Codable, Equatable {
        enum Method: String, Codable, Equatable {
            case GET, HEAD, POST
        }

        var url: String
        var method: Method
        var headers: [String: String]
        var requestBody: String? = nil
    }

    struct Formatter: Codable, Equatable {
        enum Format: String, Codable, Equatable {
            case none, currency
        }

        var format: Format
        var fraction: Int? = nil
        var length: Int? = nil
    }

    struct Rules: Codable, Equatable {
        enum Kind: String, Codable, Equatable {
            case none, equal, contains
        }

        var type: Kind
        var parseRules: String? = nil
        var value: String? = nil
        var caseSensitive: Bool
    }

    struct ValidateRequest: Encodable, Equatable {
        var metric: MetricInput
    }

    struct MetricInput: Codable, Equatable {
        var id: String? = nil
        var title: String
        var measure: String
        var type: GeneratedMetric.Kind
        var resultKind: GeneratedMetric.ResultKind? = nil
        var interval: Int? = nil
        var request: MetricRequestInput? = nil
        var formatter: Formatter? = nil
        var rules: RulesInput? = nil
        var schemaVersion: Int? = nil
        var pipeline: TransformPipeline? = nil
        var author: String? = nil
        var description: String? = nil
        var website: String? = nil
    }

    struct MetricRequestInput: Codable, Equatable {
        var url: String
        var method: String
        /// Optional on `sourceMetric` / validate. Secrets are stripped server-side; omit when unused.
        var headers: [String: String]? = nil
        var timeout: Double? = nil
        var requestBody: String? = nil
    }

    struct RulesInput: Codable, Equatable {
        var type: Rules.Kind? = nil
        var parseRules: String? = nil
        var value: String? = nil
        var caseSensitive: Bool? = nil
    }

    struct ValidateResponse: Decodable, Equatable {
        var validation: Validation
    }

    struct Validation: Codable, Equatable {
        enum ValueKind: String, Codable, Equatable {
            case content, status
        }

        var success: Bool
        var code: String?
        var message: String?
        var valueKind: ValueKind?
        var rawValue: String?
        var sampleValue: String?
        var status: Bool?
        var statusCode: Int?
        var finalUrl: String?
        var validatedAt: Date
    }
}

extension BuilderAPI.Rules {
    init(from decoder: Decoder) throws {
        let saved = try ParseRules(from: decoder)
        type = Kind(rawValue: saved.type.rawValue) ?? .none
        parseRules = saved.parseRules
        value = saved.value
        caseSensitive = saved.caseSensitive
    }
}

extension BuilderAPI.Job {
    private enum CodingKeys: String, CodingKey {
        case jobId, status, prompt, createdAt, dialog, question, error
        case requirement, draft, result, alternative, simulation
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        jobId = try container.decode(UUID.self, forKey: .jobId)
        status = try container.decode(BuilderAPI.JobStatus.self, forKey: .status)
        prompt = try container.decode(String.self, forKey: .prompt)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        dialog = try container.decodeIfPresent([BuilderAPI.DialogTurn].self, forKey: .dialog) ?? []
        question = try container.decodeIfPresent(BuilderAPI.Question.self, forKey: .question)
        error = try container.decodeIfPresent(BuilderAPI.Failure.self, forKey: .error)
        requirement = try container.decodeIfPresent(BuilderAPI.UserRequirement.self, forKey: .requirement)
        draft = try container.decodeIfPresent(BuilderAPI.DraftMetric.self, forKey: .draft)
        result = try container.decodeIfPresent(BuilderAPI.GenerateResult.self, forKey: .result)
        alternative = try container.decodeIfPresent(BuilderAPI.MetricAlternative.self, forKey: .alternative)
        simulation = try container.decodeIfPresent(Bool.self, forKey: .simulation)
    }
}
