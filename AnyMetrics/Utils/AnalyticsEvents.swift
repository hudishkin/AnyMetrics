import FirebaseAnalytics
import Foundation
import SwiftUI
import UIKit
import WidgetKit
import AnyMetricsShared

enum AnalyticsEvents {

    enum Source {
        static let gallery = "gallery"
        static let custom = "custom"
        static let imported = "import"
        static let onboarding = "onboarding"
        static let duplicate = "duplicate"
        static let generate = "generate"
    }

    enum FormStep {
        static let request = "request"
        static let value = "value"
        static let display = "display"
    }

    enum GalleryEntry {
        static let main = "main"
        static let onboarding = "onboarding"
    }

    enum ReviewSource {
        static let prompt = "prompt"
        static let about = "about"
    }

    enum PaywallSource {
        static let profile = "profile"
        static let profilePro = "profile_pro"
        static let generateNoCredits = "generate_no_credits"
        static let galleryLocked = "gallery_locked"
        static let analytics = "analytics"
        static let historyRetention = "history_retention"
    }

    enum PurchaseKind {
        static let credits = "credits"
        static let subscription = "subscription"
    }

    enum RestoreResult {
        static let restored = "restored"
        static let nothing = "nothing"
        static let failed = "failed"
    }

    enum GenerateEntry {
        static let gallery = "gallery"
        static let editWithAI = "edit_with_ai"
        static let history = "history"
    }

    enum SubscriptionManageSource {
        static let profile = "profile"
        static let paywall = "paywall"
    }

    enum ProFeature {
        static let galleryItem = "gallery_item"
        static let analytics = "analytics"
        static let historyRetention = "history_retention"
    }

    private static let autoRenewDefaultsKey = "analytics.subscription.auto_renew"
    private static let firstMetricAddedKey = "analytics.first_metric_added"
    private static let firstGenerateKey = "analytics.first_generate"
    private static let widgetAddedKey = "analytics.widget_added"

    static func onboardingShown() {
        log("onboarding_shown")
    }

    static func onboardingSkipped() {
        log("onboarding_skipped")
    }

    static func galleryOpened(entry: String) {
        log("gallery_opened", parameters: ["entry": entry])
    }

    static func metricAdded(
        source: String,
        type: TypeMetric,
        resultKind: MetricResultKind,
        galleryId: String? = nil,
        galleryGroup: String? = nil,
        isEdit: Bool? = nil
    ) {
        var parameters: [String: Any] = [
            "source": source,
            "type": type.rawValue,
            "result_kind": resultKind.rawValue
        ]
        if let galleryId {
            parameters["gallery_id"] = clipped(galleryId)
        }
        if let galleryGroup, !galleryGroup.isEmpty {
            parameters["gallery_group"] = clipped(galleryGroup)
        }
        if let isEdit {
            parameters["is_edit"] = flag(isEdit)
        }
        log("metric_added", parameters: parameters)
        trackFirstMetricAddedIfNeeded(source: source)
    }

    // MARK: - Auth & activation

    static func signInStarted(provider: String) {
        log("sign_in_started", parameters: ["provider": provider])
    }

    static func signInCompleted(provider: String) {
        log("sign_in_completed", parameters: ["provider": provider])
    }

    static func signInFailed(provider: String, error: Error) {
        log("sign_in_failed", parameters: [
            "provider": provider,
            "error_kind": authErrorKind(for: error)
        ])
    }

    static func signOut() {
        log("sign_out")
    }

    static func accountDeleted() {
        log("account_deleted")
    }

    static func proFeatureLockedTapped(feature: String) {
        log("pro_feature_locked_tapped", parameters: ["feature": feature])
    }

    static func metricAnalyticsOpened() {
        log("metric_analytics_opened")
    }

    static func metricHistoryOpened() {
        log("metric_history_opened")
    }

    static func refreshWidgetStatus() {
        guard !isPreview else { return }
        WidgetCenter.shared.getCurrentConfigurations { result in
            guard case .success(let configurations) = result else { return }
            let hasWidget = !configurations.isEmpty
            DispatchQueue.main.async {
                Analytics.setUserProperty(flag(hasWidget), forName: "has_widget")
                guard hasWidget else { return }
                let defaults = UserDefaults.standard
                guard !defaults.bool(forKey: widgetAddedKey) else { return }
                defaults.set(true, forKey: widgetAddedKey)
                log("widget_added")
            }
        }
    }

    // MARK: - Paywall & purchases

    static func paywallViewed(
        source: String,
        mode: String,
        isSignedIn: Bool,
        balance: Int
    ) {
        log("paywall_viewed", parameters: [
            "source": source,
            "mode": mode,
            "is_signed_in": flag(isSignedIn),
            "balance": balance
        ])
    }

    static func paywallDismissed(source: String, mode: String) {
        log("paywall_dismissed", parameters: [
            "source": source,
            "mode": mode
        ])
    }

    static func purchaseStarted(
        productID: String,
        kind: String,
        isMember: Bool,
        source: String
    ) {
        log("purchase_started", parameters: [
            "product_id": clipped(productID),
            "kind": kind,
            "is_member": flag(isMember),
            "source": source
        ])
    }

    static func purchaseSucceeded(
        productID: String,
        kind: String,
        credits: Int?,
        isMember: Bool,
        source: String,
        value: Decimal?,
        currency: String?,
        transactionID: String?
    ) {
        var parameters: [String: Any] = [
            "product_id": clipped(productID),
            "kind": kind,
            "is_member": flag(isMember),
            "source": source
        ]
        if let credits {
            parameters["credits"] = credits
        }
        if let value {
            parameters["value"] = NSDecimalNumber(decimal: value).doubleValue
        }
        if let currency, !currency.isEmpty {
            parameters["currency"] = currency
        }
        if let transactionID, !transactionID.isEmpty {
            parameters["transaction_id"] = clipped(transactionID)
        }
        log("purchase_succeeded", parameters: parameters)

        guard let value, let currency, !currency.isEmpty else { return }
        var purchase: [String: Any] = [
            AnalyticsParameterItemID: clipped(productID),
            AnalyticsParameterValue: NSDecimalNumber(decimal: value).doubleValue,
            AnalyticsParameterCurrency: currency
        ]
        if let transactionID, !transactionID.isEmpty {
            purchase[AnalyticsParameterTransactionID] = clipped(transactionID)
        }
        log(AnalyticsEventPurchase, parameters: purchase)
    }

    static func purchaseCancelled(productID: String, kind: String, source: String) {
        log("purchase_cancelled", parameters: [
            "product_id": clipped(productID),
            "kind": kind,
            "source": source
        ])
    }

    static func purchasePending(productID: String, kind: String, source: String) {
        log("purchase_pending", parameters: [
            "product_id": clipped(productID),
            "kind": kind,
            "source": source
        ])
    }

    static func purchaseFailed(
        productID: String,
        kind: String,
        source: String,
        error: Error
    ) {
        log("purchase_failed", parameters: [
            "product_id": clipped(productID),
            "kind": kind,
            "source": source,
            "error_kind": purchaseErrorKind(for: error)
        ])
    }

    static func restoreStarted(source: String) {
        log("restore_started", parameters: ["source": source])
    }

    static func restoreCompleted(result: String, source: String) {
        log("restore_completed", parameters: [
            "result": result,
            "source": source
        ])
    }

    static func subscriptionManageOpened(source: String) {
        log("subscription_manage_opened", parameters: ["source": source])
    }

    // MARK: - Generate

    static func generateScreenOpened(entry: String) {
        log("generate_screen_opened", parameters: ["entry": entry])
    }

    static func generatePromptSubmitted(
        isEdit: Bool,
        isFollowup: Bool,
        promptLength: Int
    ) {
        log("generate_prompt_submitted", parameters: [
            "is_edit": flag(isEdit),
            "is_followup": flag(isFollowup),
            "prompt_length": promptLength
        ])
        if !isFollowup {
            trackFirstGenerateIfNeeded(isEdit: isEdit)
        }
    }

    static func generateBlockedNoCredits(balance: Int?, required: Int?) {
        var parameters: [String: Any] = [:]
        if let balance {
            parameters["balance"] = balance
        }
        if let required {
            parameters["required"] = required
        }
        log("generate_blocked_no_credits", parameters: parameters.isEmpty ? nil : parameters)
    }

    static func generateCompleted(
        durationSeconds: Int,
        questionsCount: Int,
        isEdit: Bool
    ) {
        log("generate_completed", parameters: [
            "duration_s": durationSeconds,
            "questions_count": questionsCount,
            "is_edit": flag(isEdit)
        ])
    }

    static func generateFailed(
        durationSeconds: Int,
        errorKind: String,
        isEdit: Bool
    ) {
        log("generate_failed", parameters: [
            "duration_s": durationSeconds,
            "error_kind": errorKind,
            "is_edit": flag(isEdit)
        ])
    }

    static func generateCancelled(
        durationSeconds: Int,
        questionsCount: Int,
        isEdit: Bool
    ) {
        log("generate_cancelled", parameters: [
            "duration_s": durationSeconds,
            "questions_count": questionsCount,
            "is_edit": flag(isEdit)
        ])
    }

    static func generateExampleSelected(exampleID: String) {
        log("generate_example_selected", parameters: ["example_id": clipped(exampleID)])
    }

    static func generateQuestionShown(isEdit: Bool) {
        log("generate_question_shown", parameters: ["is_edit": flag(isEdit)])
    }

    static func generateAnswerSent(promptLength: Int, isEdit: Bool) {
        log("generate_answer_sent", parameters: [
            "prompt_length": promptLength,
            "is_edit": flag(isEdit)
        ])
    }

    static func generateHistoryOpened() {
        log("generate_history_opened")
    }

    static func generateRetry() {
        log("generate_retry")
    }

    static func generateReset(reason: String) {
        log("generate_reset", parameters: ["reason": reason])
    }

    static func paywallModeChanged(mode: String, source: String) {
        log("paywall_mode_changed", parameters: [
            "mode": mode,
            "source": source
        ])
    }

    static func paywallProductSelected(productID: String, kind: String, source: String) {
        log("paywall_product_selected", parameters: [
            "product_id": clipped(productID),
            "kind": kind,
            "source": source
        ])
    }

    static func paywallProductsFailed(source: String, error: Error) {
        log("paywall_products_failed", parameters: [
            "source": source,
            "error_kind": purchaseErrorKind(for: error)
        ])
    }

    static func purchaseRecovered(productID: String?, credits: Int?) {
        var parameters: [String: Any] = [:]
        if let productID, !productID.isEmpty {
            parameters["product_id"] = clipped(productID)
        }
        if let credits {
            parameters["credits"] = credits
        }
        log("purchase_recovered", parameters: parameters.isEmpty ? nil : parameters)
    }

    static func metricFormStarted() {
        log("metric_form_started")
    }

    static func metricFormStep(_ step: String) {
        log("metric_form_step", parameters: ["step": step])
    }

    static func metricFormSaved() {
        log("metric_form_saved")
    }

    static func metricFormAbandoned(step: String) {
        log("metric_form_abandoned", parameters: ["step": step])
    }

    static func metricRequestTested(success: Bool, error: Error? = nil) {
        var parameters: [String: Any] = ["success": flag(success)]
        if let error {
            parameters["error_kind"] = errorKind(for: error)
        }
        log("metric_request_tested", parameters: parameters)
    }

    static func widgetGuideShown() {
        log("widget_guide_shown")
    }

    static func widgetGuideDismissed(dontShowAgain: Bool) {
        log("widget_guide_dismissed", parameters: ["dont_show_again": flag(dontShowAgain)])
        refreshWidgetStatus()
    }

    static func appLinkCopied() {
        log("app_link_copied")
    }

    static func metricShared(
        includeRequest: Bool,
        includesFile: Bool,
        includeHeaders: Bool,
        kind: String,
        activity: String?
    ) {
        var parameters: [String: Any] = [
            "include_request": flag(includeRequest),
            "includes_file": flag(includesFile),
            "include_headers": flag(includeHeaders),
            "kind": kind
        ]
        if let activity, !activity.isEmpty {
            parameters["activity"] = clipped(activity)
        }
        log("metric_shared", parameters: parameters)
        if isCopyActivity(activity) {
            appLinkCopied()
        }
    }

    static func metricShareCancelled() {
        log("metric_share_cancelled")
    }

    static func metricEdited(type: TypeMetric, resultKind: MetricResultKind) {
        log("metric_edited", parameters: [
            "type": type.rawValue,
            "result_kind": resultKind.rawValue
        ])
    }

    static func metricDeleted(isStarter: Bool) {
        log("metric_deleted", parameters: ["is_starter": flag(isStarter)])
    }

    static func metricRefreshed(success: Bool, error: Error? = nil) {
        var parameters: [String: Any] = ["success": flag(success)]
        if let error {
            parameters["error_kind"] = errorKind(for: error)
        }
        log("metric_refreshed", parameters: parameters)
    }

    static func libraryRefreshed(librarySize: Int, failedCount: Int) {
        log("library_refreshed", parameters: [
            "library_size": librarySize,
            "failed_count": failedCount
        ])
    }

    static func syncLibrary(_ metrics: Metrics) {
        guard !isPreview else { return }
        let customCount = metrics.values.filter { !StarterMetric.isStarter($0.id) }.count
        Analytics.setUserProperty(String(metrics.count), forName: "metrics_count")
        Analytics.setUserProperty(String(customCount), forName: "custom_metrics_count")
        Analytics.setUserProperty(flag(AppSettings.hasCompletedOnboarding), forName: "onboarding_done")
    }

    /// Monetization user properties from `/v1/me`. Also emits `subscription_auto_renew_changed` when auto-renew flips.
    static func syncMonetization(_ account: BuilderAPI.Account?) {
        guard !isPreview else { return }
        guard let account else {
            Analytics.setUserProperty(nil, forName: "is_pro")
            Analytics.setUserProperty(nil, forName: "subscription_status")
            Analytics.setUserProperty(nil, forName: "auto_renew")
            Analytics.setUserProperty(nil, forName: "has_paid")
            Analytics.setUserProperty(nil, forName: "credits_balance_bucket")
            UserDefaults.standard.removeObject(forKey: autoRenewDefaultsKey)
            return
        }
        Analytics.setUserProperty(flag(account.subscription.pro), forName: "is_pro")
        Analytics.setUserProperty(account.subscription.status.rawValue, forName: "subscription_status")
        Analytics.setUserProperty(flag(account.paid), forName: "has_paid")
        Analytics.setUserProperty(creditsBucket(account.balance), forName: "credits_balance_bucket")
        if let autoRenewing = account.subscription.autoRenewing {
            Analytics.setUserProperty(flag(autoRenewing), forName: "auto_renew")
            let defaults = UserDefaults.standard
            if defaults.object(forKey: autoRenewDefaultsKey) != nil {
                let previous = defaults.bool(forKey: autoRenewDefaultsKey)
                if previous != autoRenewing {
                    log("subscription_auto_renew_changed", parameters: [
                        "from": flag(previous),
                        "to": flag(autoRenewing)
                    ])
                }
            }
            defaults.set(autoRenewing, forKey: autoRenewDefaultsKey)
        } else {
            Analytics.setUserProperty(nil, forName: "auto_renew")
        }
    }

    static func reviewShown(trigger: ReviewHandler.Trigger, librarySize: Int) {
        log("review_shown", parameters: [
            "trigger": trigger.analyticsValue,
            "library_size": librarySize
        ])
    }

    static func reviewLater() {
        log("review_later")
    }

    static func reviewCompleted(source: String) {
        log("review_completed", parameters: ["source": source])
    }

    static func reviewDeclined() {
        log("review_declined")
    }

    private static func log(_ name: String, parameters: [String: Any]? = nil) {
        guard !isPreview else { return }
        Analytics.logEvent(name, parameters: parameters)
    }

    private static func flag(_ value: Bool) -> String {
        value ? "true" : "false"
    }

    private static func clipped(_ value: String) -> String {
        String(value.prefix(100))
    }

    private static func errorKind(for error: Error) -> String {
        if let fetcherError = error as? FetcherError {
            switch fetcherError {
            case .httpError:
                return "http"
            case .invalidData, .parseFailed:
                return "parse"
            }
        }
        if error is URLError {
            return "network"
        }
        return "unknown"
    }

    private static func purchaseErrorKind(for error: Error) -> String {
        if let purchase = error as? CreditPurchaseError {
            switch purchase {
            case .cancelled:
                return "cancelled"
            case .pending:
                return "pending"
            case .unavailable:
                return "unavailable"
            }
        }
        if let client = error as? BuilderAPI.ClientError {
            switch client {
            case .missingSession:
                return "session"
            case .transport:
                return "network"
            case .invalidResponse:
                return "invalid_response"
            case .status(let code, _):
                return "http_\(code)"
            }
        }
        if error is URLError {
            return "network"
        }
        return "unknown"
    }

    static func generationErrorKind(for error: Error) -> String {
        if let client = error as? BuilderAPI.ClientError {
            switch client {
            case .missingSession:
                return "session"
            case .transport:
                return "network"
            case .invalidResponse:
                return "invalid_response"
            case .status(_, let failure):
                if let code = failure?.code, !code.isEmpty {
                    return clipped(code.lowercased())
                }
                return "http"
            }
        }
        if error is URLError {
            return "network"
        }
        return "unknown"
    }

    private static func creditsBucket(_ balance: Int) -> String {
        switch balance {
        case ...0:
            return "0"
        case 1...4:
            return "1_4"
        case 5...14:
            return "5_14"
        default:
            return "15_plus"
        }
    }

    private static func trackFirstMetricAddedIfNeeded(source: String) {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: firstMetricAddedKey) else { return }
        defaults.set(true, forKey: firstMetricAddedKey)
        var parameters: [String: Any] = ["source": source]
        if let installed = AppSettings.firstOpenAt {
            parameters["time_to_first_metric_s"] = max(0, Int(Date().timeIntervalSince(installed)))
        }
        log("first_metric_added", parameters: parameters)
    }

    private static func trackFirstGenerateIfNeeded(isEdit: Bool) {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: firstGenerateKey) else { return }
        defaults.set(true, forKey: firstGenerateKey)
        var parameters: [String: Any] = ["is_edit": flag(isEdit)]
        if let installed = AppSettings.firstOpenAt {
            parameters["time_to_first_generate_s"] = max(0, Int(Date().timeIntervalSince(installed)))
        }
        log("first_generate", parameters: parameters)
    }

    private static func isCopyActivity(_ activity: String?) -> Bool {
        guard let activity, !activity.isEmpty else { return false }
        if activity == UIActivity.ActivityType.copyToPasteboard.rawValue {
            return true
        }
        return activity.lowercased().contains("copy")
    }

    private static func authErrorKind(for error: Error) -> String {
        if let signIn = error as? ProviderSignInError {
            switch signIn {
            case .cancelled:
                return "cancelled"
            case .notConfigured:
                return "not_configured"
            case .failed:
                return "failed"
            }
        }
        if let client = error as? BuilderAPI.ClientError {
            switch client {
            case .missingSession:
                return "session"
            case .transport:
                return "network"
            case .invalidResponse:
                return "invalid_response"
            case .status(let code, _):
                return "http_\(code)"
            }
        }
        if error is URLError {
            return "network"
        }
        return "unknown"
    }
}

/// Tracks one pass through the new-metric form. Edit flows use `inactive`.
final class MetricFormSession {
    static let inactive = MetricFormSession(tracksFunnel: false)

    private let tracksFunnel: Bool
    private var started = false
    private var finished = false
    private var reached: Set<String> = []
    private var furthest = AnalyticsEvents.FormStep.request

    init(tracksFunnel: Bool) {
        self.tracksFunnel = tracksFunnel
    }

    func begin() {
        guard tracksFunnel else { return }
        started = true
        finished = false
        furthest = AnalyticsEvents.FormStep.request
        reached = [AnalyticsEvents.FormStep.request]
        AnalyticsEvents.metricFormStarted()
        AnalyticsEvents.metricFormStep(AnalyticsEvents.FormStep.request)
    }

    func advance(to step: String) {
        guard tracksFunnel, started, !finished else { return }
        if rank(of: step) > rank(of: furthest) {
            furthest = step
        }
        guard reached.insert(step).inserted else { return }
        AnalyticsEvents.metricFormStep(step)
    }

    func markSaved() {
        guard tracksFunnel, started, !finished else { return }
        finished = true
        AnalyticsEvents.metricFormSaved()
    }

    func abandonIfNeeded() {
        guard tracksFunnel, started, !finished else { return }
        finished = true
        AnalyticsEvents.metricFormAbandoned(step: furthest)
    }

    private func rank(of step: String) -> Int {
        switch step {
        case AnalyticsEvents.FormStep.value:
            return 1
        case AnalyticsEvents.FormStep.display:
            return 2
        default:
            return 0
        }
    }
}

private struct MetricFormSessionKey: EnvironmentKey {
    static let defaultValue = MetricFormSession.inactive
}

extension EnvironmentValues {
    var metricFormSession: MetricFormSession {
        get { self[MetricFormSessionKey.self] }
        set { self[MetricFormSessionKey.self] = newValue }
    }
}
