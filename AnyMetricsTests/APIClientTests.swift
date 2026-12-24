import XCTest
import AnyMetricsShared
@testable import AnyMetrics

final class APIClientTests: XCTestCase {

    private var transport: ScriptedTransport!
    private var client: APIClient!

    override func setUp() {
        let transport = ScriptedTransport()
        self.transport = transport
        client = APIClient(
            baseURL: APIServer.local.baseURL,
            token: "session-token",
            transport: { request in
                try await transport.send(request)
            }
        )
    }

    func testAppVersionHeaderOnPublicAndAuthenticatedRequests() async throws {
        let version = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
        XCTAssertFalse(version.isEmpty)
        transport.responses = [
            .success((200, apiJSON(#"{"status":"ok"}"#))),
            .success((200, apiJSON(completedJobJSON))),
            .success((204, Data()))
        ]

        _ = try await client.health()
        _ = try await client.job(apiJobID)
        try await client.logOut()

        XCTAssertEqual(transport.requests.count, 3)
        for request in transport.requests {
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-AnyMetrics-App-Version"), version)
        }
    }

    func testHealthUsesTheLocalOriginAndNoSession() async throws {
        client.token = "session-token"
        transport.responses = [.success((200, apiJSON(#"{"status":"ok"}"#)))]

        let health = try await client.health()

        XCTAssertEqual(health.status, .ok)
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.absoluteString, "http://127.0.0.1:3000/health")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(request.httpBody)
    }

    func testSignInProvidersOmitsUnconfiguredProvidersAndNeedsNoSession() async throws {
        transport.responses = [.success((200, apiJSON(#"{"providers":["apple","google"]}"#)))]

        let providers = try await client.signInProviders()

        XCTAssertEqual(providers.providers, [.apple, .google])
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.path, "/v1/auth/providers")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
    }

    func testGallerySendsOptionalBearerAndDecodesLockedProCards() async throws {
        let body = """
        {"pro":{"name":"Pro","tags":"pro,premium","lock":true,"metrics":[
          {"id":"2199d6b2-9bbf-573a-9fca-8c0d01ce4f5b","title":"App Store Rating","measure":"Average rating",
           "type":"json","pro":true,"lock":true}
        ]},"groups":[{"name":"Popular","tags":"featured","metrics":[
          {"id":"80d9fc21-3e2d-41b6-93ec-0d5474cb0758","title":"Stars","measure":"GitHub","type":"json",
           "request":{"url":"https://example.com/stars","method":"GET"}},
          {"id":"11a0b2c3-4d5e-4f60-a7b8-c9d0e1f20314","title":"Pro Stars","measure":"GitHub","type":"json",
           "pro":true,"lock":true}
        ]}]}
        """
        transport.responses = [.success((200, apiJSON(body)))]

        let gallery = try await client.gallery()

        XCTAssertEqual(gallery.pro?.name, "Pro")
        XCTAssertEqual(gallery.pro?.metrics.count, 1)
        XCTAssertTrue(gallery.pro?.metrics[0].lock == true)
        XCTAssertNil(gallery.pro?.metrics[0].request)
        XCTAssertEqual(gallery.groups.count, 1)
        XCTAssertEqual(gallery.groups[0].metrics.count, 2)
        XCTAssertEqual(gallery.groups[0].metrics[0].title, "Stars")
        XCTAssertNotNil(gallery.groups[0].metrics[0].request)
        XCTAssertTrue(gallery.groups[0].metrics[1].pro)
        XCTAssertTrue(gallery.groups[0].metrics[1].lock)
        XCTAssertNil(gallery.groups[0].metrics[1].request)
        XCTAssertEqual(gallery.sections.map(\.name), ["Pro", "Popular"])
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.url?.path, "/v1/gallery")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer session-token")
    }

    func testAppleSignInOmitsEmptyFieldsAndDoesNotSendTheStoredToken() async throws {
        transport.responses = [.success((200, apiJSON(apiSessionJSON)))]

        let session = try await client.signInWithApple(
            BuilderAPI.AppleSignIn(identityToken: "apple-token", name: "Ada")
        )

        XCTAssertEqual(session.token, "opaque-session-token")
        XCTAssertEqual(session.user.id, apiUserID)
        XCTAssertEqual(session.user.email, "ada@privaterelay.appleid.com")
        XCTAssertEqual(session.balance, 0)
        XCTAssertFalse(session.paid)
        XCTAssertEqual(session.subscription, BuilderAPI.Subscription.none)
        XCTAssertFalse(session.subscription.pro)
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.url?.path, "/v1/auth/apple")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        let body = apiObject(request.httpBody)
        XCTAssertEqual(body["identityToken"] as? String, "apple-token")
        XCTAssertEqual(body["name"] as? String, "Ada")
        XCTAssertNil(body["nonce"])
    }

    func testGenerateSendsTheBearerTokenAndIdempotencyKey() async throws {
        let job = #"{"jobId":"80d9fc21-3e2d-41b6-93ec-0d5474cb0758","status":"queued"}"#
        transport.responses = [.success((202, apiJSON(job)))]

        let accepted = try await client.generate(
            BuilderAPI.GenerateRequest(prompt: "Star count", locale: "ru-RU"),
            idempotencyKey: "one-search"
        )

        XCTAssertEqual(accepted.jobId, apiJobID)
        XCTAssertEqual(accepted.status, .queued)
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer session-token")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Idempotency-Key"), "one-search")
        XCTAssertNil(request.url?.query)
        let body = apiObject(request.httpBody)
        XCTAssertEqual(body["prompt"] as? String, "Star count")
        XCTAssertEqual(body["locale"] as? String, "ru-RU")
        XCTAssertNil(body["sourceUrl"])
        XCTAssertNil(body["sourceMetric"])
    }

    func testGenerateEncodesSourceMetricWithoutHeaders() async throws {
        let job = #"{"jobId":"80d9fc21-3e2d-41b6-93ec-0d5474cb0758","status":"queued"}"#
        transport.responses = [.success((202, apiJSON(job)))]

        let accepted = try await client.generate(
            BuilderAPI.GenerateRequest(
                prompt: "Show forks instead of stars",
                locale: "en-US",
                sourceMetric: BuilderAPI.MetricInput(
                    title: "Stars",
                    measure: "Stars",
                    type: .json,
                    request: BuilderAPI.MetricRequestInput(
                        url: "https://api.github.com/repos/hudishkin/AnyMetrics",
                        method: "GET"
                    ),
                    rules: BuilderAPI.RulesInput(type: .none, parseRules: "stargazers_count")
                )
            ),
            idempotencyKey: "update-metric"
        )

        XCTAssertEqual(accepted.status, .queued)
        let body = apiObject(try XCTUnwrap(transport.requests.first?.httpBody))
        XCTAssertNil(body["sourceUrl"])
        let metric = try XCTUnwrap(body["sourceMetric"] as? [String: Any])
        XCTAssertEqual(metric["title"] as? String, "Stars")
        XCTAssertEqual(metric["measure"] as? String, "Stars")
        XCTAssertEqual(metric["type"] as? String, "json")
        let request = try XCTUnwrap(metric["request"] as? [String: Any])
        XCTAssertEqual(request["url"] as? String, "https://api.github.com/repos/hudishkin/AnyMetrics")
        XCTAssertEqual(request["method"] as? String, "GET")
        XCTAssertNil(request["headers"])
        let rules = try XCTUnwrap(metric["rules"] as? [String: Any])
        XCTAssertEqual(rules["parseRules"] as? String, "stargazers_count")
    }

    func testMissingSessionDoesNotHitTheNetwork() async {
        client.token = nil

        do {
            _ = try await client.me()
            XCTFail("Expected a missing session")
        } catch let error as BuilderAPI.ClientError {
            XCTAssertEqual(error, .missingSession)
        } catch {
            XCTFail("Unexpected error \(error)")
        }
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testPaymentRequiredExposesBalanceAndCost() async {
        let body = """
        {"error":{"code":"PAYMENT_REQUIRED","message":"The account balance is too low.","balance":0,"required":1}}
        """
        transport.responses = [.success((402, apiJSON(body)))]

        do {
            _ = try await client.generate(BuilderAPI.GenerateRequest(prompt: "Stars"))
            XCTFail("Expected payment required")
        } catch let error as BuilderAPI.ClientError {
            XCTAssertEqual(error.failure?.code, "PAYMENT_REQUIRED")
            XCTAssertEqual(error.failure?.balance, 0)
            XCTAssertEqual(error.failure?.required, 1)
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    func testFastifyErrorHasNoApplicationCode() async {
        let body = #"{"statusCode":500,"error":"Internal Server Error","message":"queue failed"}"#
        transport.responses = [.success((500, apiJSON(body)))]

        do {
            _ = try await client.billing()
            XCTFail("Expected a server error")
        } catch let error as BuilderAPI.ClientError {
            XCTAssertEqual(error.failure?.code, nil)
            XCTAssertEqual(error.failure?.message, "queue failed")
            if case .status(500, _) = error {} else {
                XCTFail("Expected HTTP 500")
            }
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    func testExportOfGeneratedCSVUsesVerifiedLayoutOnly() async throws {
        for (features, version) in [([String](), "0.2"), (["tab"], "0.3"), (nil, "0.3")] as [([String]?, String)] {
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: apiJSON(completedJobJSON)) as? [String: Any])
            var result = try XCTUnwrap(json["result"] as? [String: Any])
            var generated = try XCTUnwrap(result["metric"] as? [String: Any])
            generated["type"] = "csv"
            generated["schemaVersion"] = 2
            result["metric"] = generated
            result["requiredCsvFeatures"] = features
            json["result"] = result
            transport.responses = [.success((200, try JSONSerialization.data(withJSONObject: json)))]
            let job = try await client.job(apiJobID)
            let metric = try XCTUnwrap(GeneratedMetricAdapter.metric(from: job))
            let saved = try JSONDecoder().decode(Metric.self, from: JSONEncoder().encode(metric))
            XCTAssertEqual(saved.legacyCSV, metric.legacyCSV)
            XCTAssertEqual(try MetricItemImportData.exportData(for: saved).version, version)
        }
    }

    func testCompletedJobDecodesTheMetricAndValidationTime() async throws {
        transport.responses = [.success((200, apiJSON(completedJobJSON)))]

        let job = try await client.job(apiJobID)

        let header = try XCTUnwrap(transport.requests.first?.value(forHTTPHeaderField: "X-AnyMetrics-Capabilities"))
        let profile = try JSONDecoder().decode(RuntimeCapabilities.self, from: Data(header.utf8))
        XCTAssertEqual(profile, .current)
        XCTAssertLessThanOrEqual(header.utf8.count, 4096)
        XCTAssertEqual(job.status, .completed)
        XCTAssertEqual(job.result?.metric.title, "AnyMetrics Stars")
        XCTAssertEqual(job.result?.metric.type, .json)
        XCTAssertEqual(job.result?.metric.request.headers, [:])
        XCTAssertEqual(job.result?.validation.sampleValue, "10")
        XCTAssertEqual(job.result?.source.kind, .publicAPI)
        XCTAssertEqual(job.dialog, [])
        XCTAssertEqual(job.result?.source.name, "GitHub")
        XCTAssertEqual(job.result?.source.website, "https://github.com")
        XCTAssertEqual(job.result?.metric.author, "GitHub")
        XCTAssertEqual(job.result?.metric.website, "https://github.com")
        XCTAssertNil(job.simulation)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        XCTAssertEqual(
            job.result?.validation.validatedAt,
            formatter.date(from: "2026-11-05T12:00:00.000Z")
        )
        XCTAssertEqual(
            transport.requests.first?.url?.absoluteString,
            "http://127.0.0.1:3000/v1/jobs/80d9fc21-3e2d-41b6-93ec-0d5474cb0758"
        )
    }

    func testNeedsInputAndAuthRequiredKeepTheirExtraFields() async throws {
        transport.responses = [
            .success((200, apiJSON(needsInputJSON))),
            .success((200, apiJSON(authRequiredJSON)))
        ]

        let question = try await client.job(apiJobID)
        XCTAssertEqual(question.status, .needsInput)
        XCTAssertEqual(question.question?.options, ["Stars", "Forks"])
        XCTAssertEqual(question.question?.allowsFreeText, true)
        XCTAssertEqual(question.question?.optionPreviews?.count, 2)
        XCTAssertEqual(question.question?.preview(for: "Stars")?.url, "https://api.github.com/repos/hudishkin/AnyMetrics")
        XCTAssertEqual(question.question?.preview(for: "Stars")?.snippet, "stargazers_count")
        XCTAssertEqual(question.question?.preview(for: "Forks")?.url, "https://api.github.com/repos/hudishkin/AnyMetrics")
        XCTAssertNil(question.question?.preview(for: "Missing"))
        XCTAssertEqual(question.dialog.count, 1)
        XCTAssertEqual(question.dialog[0].question.text, "Stars or forks?")
        XCTAssertEqual(question.dialog[0].question.optionPreviews?.count, 2)
        XCTAssertNil(question.dialog[0].answer)
        XCTAssertNil(question.dialog[0].answeredAt)

        let failed = try await client.job(apiJobID)
        XCTAssertEqual(failed.status, .failed)
        XCTAssertEqual(failed.error?.code, "AUTH_REQUIRED")
        XCTAssertEqual(failed.requirement?.kind, .apiKey)
        XCTAssertEqual(failed.draft?.validated, false)
        XCTAssertEqual(failed.draft?.metric.rules.parseRules, "main.temp")
        XCTAssertEqual(failed.dialog.count, 1)
        XCTAssertEqual(failed.dialog[0].question.text, "Which repository?")
        XCTAssertEqual(failed.dialog[0].question.options, [])
        XCTAssertEqual(failed.dialog[0].answer, "hudishkin/AnyMetrics")
        let answered = ISO8601DateFormatter()
        answered.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        XCTAssertEqual(failed.dialog[0].answeredAt, answered.date(from: "2026-11-08T12:01:05.000Z"))
    }

    func testValidateDoesNotSendASession() async throws {
        let body = """
        {"validation":{"success":false,"message":"missed","validatedAt":"2026-11-05T12:00:00Z"}}
        """
        transport.responses = [.success((200, apiJSON(body)))]
        let metric = BuilderAPI.MetricInput(title: "Stars", measure: "Stars", type: .json)

        let response = try await client.validate(BuilderAPI.ValidateRequest(metric: metric))

        XCTAssertFalse(response.validation.success)
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(request.url?.path, "/v1/metrics/validate")
    }

    func testJobsListsTheAccountNewestFirst() async throws {
        let body = """
        {"jobs":[
          {"jobId":"80d9fc21-3e2d-41b6-93ec-0d5474cb0758","status":"completed","prompt":"Star count","createdAt":"2026-11-08T12:00:00.000Z"},
          {"jobId":"11a0b2c3-4d5e-4f60-a7b8-c9d0e1f20314","status":"failed","prompt":"погода в Москве","createdAt":"2026-11-08T11:00:00.000Z"}
        ]}
        """
        transport.responses = [.success((200, apiJSON(body)))]

        let list = try await client.jobs()

        XCTAssertEqual(list.jobs.map(\.status), [.completed, .failed])
        XCTAssertEqual(list.jobs.map(\.prompt), ["Star count", "погода в Москве"])
        XCTAssertEqual(list.jobs.first?.jobId, apiJobID)
        XCTAssertNil(list.jobs.first?.question)
        XCTAssertNil(list.jobs.first?.simulation)
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.path, "/v1/jobs")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer session-token")
    }

    func testRegisterPushDeviceSendsOptionalBearerAndLocale() async throws {
        transport.responses = [.success((200, apiJSON(#"{"registered":true,"userId":"6f1e5c3a-1b7d-4e2a-9c0d-8a4b2f6e1d30"}"#)))]

        let device = try await client.registerPushDevice(
            BuilderAPI.PushDeviceRequest(token: "aabbccdd", platform: .ios, locale: "ru-RU", sandbox: true)
        )

        XCTAssertTrue(device.registered)
        XCTAssertEqual(device.userId, apiUserID)
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.httpMethod, "PUT")
        XCTAssertEqual(request.url?.path, "/v1/push/devices")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer session-token")
        let body = apiObject(request.httpBody)
        XCTAssertEqual(body["token"] as? String, "aabbccdd")
        XCTAssertEqual(body["platform"] as? String, "ios")
        XCTAssertEqual(body["locale"] as? String, "ru-RU")
        XCTAssertEqual(body["sandbox"] as? Bool, true)
    }

    func testRegisterPushDeviceOmitsAuthorizationWhenGuest() async throws {
        client.token = nil
        transport.responses = [.success((200, apiJSON(#"{"registered":true,"userId":null}"#)))]

        let device = try await client.registerPushDevice(
            BuilderAPI.PushDeviceRequest(token: "aabbccdd", sandbox: false)
        )

        XCTAssertTrue(device.registered)
        XCTAssertNil(device.userId)
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        let body = apiObject(request.httpBody)
        XCTAssertEqual(body["token"] as? String, "aabbccdd")
        XCTAssertEqual(body["platform"] as? String, "ios")
        XCTAssertEqual(body["sandbox"] as? Bool, false)
    }

    func testDeletePushDeviceSendsTokenBody() async throws {
        transport.responses = [.success((204, Data()))]

        try await client.deletePushDevice(BuilderAPI.PushTokenRequest(token: "aabbccdd"))

        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.httpMethod, "DELETE")
        XCTAssertEqual(request.url?.path, "/v1/push/devices")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer session-token")
        let body = apiObject(request.httpBody)
        XCTAssertEqual(body["token"] as? String, "aabbccdd")
    }

    func testPushPayloadDecodesJobAndAccountKinds() throws {
        let jobInfo: [AnyHashable: Any] = [
            "aps": ["alert": ["title": "Ready", "body": "Metric found"], "sound": "default"],
            "kind": "metric_found",
            "jobId": "80d9fc21-3e2d-41b6-93ec-0d5474cb0758",
            "status": "completed"
        ]
        let job = try XCTUnwrap(PushNotificationService.decodePayload(jobInfo))
        XCTAssertEqual(job.kind, .metricFound)
        XCTAssertEqual(job.jobId, apiJobID)
        XCTAssertEqual(job.status, .completed)

        let balanceInfo: [AnyHashable: Any] = [
            "aps": ["alert": ["title": "Credits", "body": "Topped up"]],
            "kind": "balance_topped_up",
            "balance": 12,
            "credited": 5
        ]
        let balance = try XCTUnwrap(PushNotificationService.decodePayload(balanceInfo))
        XCTAssertEqual(balance.kind, .balanceToppedUp)
        XCTAssertEqual(balance.balance, 12)
        XCTAssertEqual(balance.credited, 5)

        let futureInfo: [AnyHashable: Any] = [
            "aps": ["alert": ["title": "New", "body": "Something else"]],
            "kind": "future_event"
        ]
        let future = try XCTUnwrap(PushNotificationService.decodePayload(futureInfo))
        XCTAssertEqual(future.kind, .unknown)
    }

    func testSimulationGenerateSendsTestModeAndKeepsTheFlagOnTheJob() async throws {
        let queued = #"{"jobId":"80d9fc21-3e2d-41b6-93ec-0d5474cb0758","status":"queued"}"#
        let waiting = """
        {"jobId":"80d9fc21-3e2d-41b6-93ec-0d5474cb0758","status":"needs_input","simulation":true,"prompt":"погода","createdAt":"2026-11-08T12:00:00.000Z","question":{"text":"Какой показатель показать?","options":["Значение","Изменение"],"allowsFreeText":true}}
        """
        let list = """
        {"jobs":[{"jobId":"80d9fc21-3e2d-41b6-93ec-0d5474cb0758","status":"needs_input","prompt":"погода","createdAt":"2026-11-08T12:00:00.000Z","simulation":true,"question":{"text":"Какой показатель показать?","options":["Значение","Изменение"],"allowsFreeText":true}}]}
        """
        transport.responses = [
            .success((202, apiJSON(queued))),
            .success((200, apiJSON(waiting))),
            .success((200, apiJSON(list)))
        ]

        let accepted = try await client.generate(
            BuilderAPI.GenerateRequest(prompt: "погода", locale: "ru-RU"),
            idempotencyKey: "sim",
            simulation: true
        )

        XCTAssertEqual(accepted.status, .queued)
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.url?.path, "/v1/metrics/generate")
        XCTAssertEqual(request.url?.query, "test=1")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Idempotency-Key"), "sim")

        let job = try await client.job(apiJobID)
        XCTAssertEqual(job.simulation, true)
        XCTAssertEqual(job.question?.options, ["Значение", "Изменение"])

        let summary = try await client.jobs().jobs.first
        XCTAssertEqual(summary?.simulation, true)
        XCTAssertEqual(summary?.question?.text, "Какой показатель показать?")
        XCTAssertEqual(summary?.question?.allowsFreeText, true)
    }
}

let completedJobJSON = """
{
  "jobId": "80d9fc21-3e2d-41b6-93ec-0d5474cb0758",
  "status": "completed",
  "prompt": "Star count",
  "createdAt": "2026-11-08T12:00:00.000Z",
  "result": {
    "metric": {
      "id": "b3c1c2e0-7c2a-4e0a-9a1a-6c1e0b7a1111",
      "title": "AnyMetrics Stars",
      "measure": "Stars",
      "type": "json",
      "resultKind": "content",
      "interval": 21600,
      "request": {
        "url": "https://api.github.com/repos/hudishkin/AnyMetrics",
        "method": "GET",
        "headers": {}
      },
      "formatter": { "format": "none" },
      "rules": { "type": "none", "parseRules": "stargazers_count", "caseSensitive": false },
      "author": "GitHub",
      "website": "https://github.com"
    },
    "validation": {
      "success": true,
      "valueKind": "content",
      "rawValue": "10",
      "sampleValue": "10",
      "statusCode": 200,
      "finalUrl": "https://api.github.com/repos/hudishkin/AnyMetrics",
      "validatedAt": "2026-11-05T12:00:00.000Z"
    },
    "source": {
      "kind": "public_api",
      "name": "GitHub",
      "url": "https://api.github.com/repos/hudishkin/AnyMetrics",
      "website": "https://github.com"
    }
  }
}
"""

let needsInputJSON = """
{
  "jobId": "80d9fc21-3e2d-41b6-93ec-0d5474cb0758",
  "status": "needs_input",
  "prompt": "Stars or forks of hudishkin/AnyMetrics",
  "createdAt": "2026-11-08T12:00:00.000Z",
  "question": {
    "text": "Stars or forks?",
    "options": ["Stars", "Forks"],
    "allowsFreeText": true,
    "optionPreviews": [
      {
        "option": "Stars",
        "url": "https://api.github.com/repos/hudishkin/AnyMetrics",
        "snippet": "stargazers_count"
      },
      {
        "option": "Forks",
        "url": "https://api.github.com/repos/hudishkin/AnyMetrics",
        "snippet": "forks_count"
      }
    ]
  },
  "dialog": [
    {
      "question": {
        "text": "Stars or forks?",
        "options": ["Stars", "Forks"],
        "allowsFreeText": true,
        "optionPreviews": [
          {
            "option": "Stars",
            "url": "https://api.github.com/repos/hudishkin/AnyMetrics",
            "snippet": "stargazers_count"
          },
          {
            "option": "Forks",
            "url": "https://api.github.com/repos/hudishkin/AnyMetrics",
            "snippet": "forks_count"
          }
        ]
      },
      "askedAt": "2026-11-08T12:01:30.000Z"
    }
  ]
}
"""

private let authRequiredJSON = """
{
  "jobId": "80d9fc21-3e2d-41b6-93ec-0d5474cb0758",
  "status": "failed",
  "prompt": "погода в Москве",
  "createdAt": "2026-11-08T12:00:00.000Z",
  "error": {
    "code": "AUTH_REQUIRED",
    "message": "The source responds only with a key."
  },
  "dialog": [
    {
      "question": { "text": "Which repository?", "options": [], "allowsFreeText": true },
      "askedAt": "2026-11-08T12:00:20.000Z",
      "answer": "hudishkin/AnyMetrics",
      "answeredAt": "2026-11-08T12:01:05.000Z"
    }
  ],
  "requirement": {
    "kind": "api_key",
    "text": "Get a key from the provider.",
    "url": "https://openweathermap.org/api"
  },
  "draft": {
    "validated": false,
    "metric": {
      "id": "b3c1c2e0-7c2a-4e0a-9a1a-6c1e0b7a1111",
      "title": "Weather",
      "measure": "°C",
      "type": "json",
      "resultKind": "content",
      "interval": 21600,
      "request": {
        "url": "https://api.openweathermap.org/data/2.5/weather",
        "method": "GET",
        "headers": {}
      },
      "formatter": { "format": "none" },
      "rules": { "type": "none", "parseRules": "main.temp", "caseSensitive": false }
    }
  }
}
"""
