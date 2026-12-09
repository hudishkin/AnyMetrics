# Privacy & analytics

**Your data stays on your device.**

- Metrics — URLs, headers, API keys, bodies, values — are stored locally in the app's private storage, shared only with the AnyMetrics widget. Nothing is synced to iCloud or sent to us.
- Requests go **directly** from your iPhone to your endpoint. There is no proxy or AnyMetrics server in between.
- When you share or export a metric, you choose whether to include the request. The app warns you that it may contain API keys.
- The Gallery list is downloaded from [GitHub](https://github.com/hudishkin/AnyMetricsGallery).

AnyMetrics also sends **anonymous usage events** (Google Analytics for Firebase) and **crash reports** (Firebase Crashlytics). They help us see which features are used and where people get stuck — nothing more.

**Never sent:** your URLs, headers, tokens, request bodies, responses, metric titles or values. No account IDs, no email, no generation prompts, no advertising identifier (IDFA) — the app uses `FirebaseAnalyticsCore` without ad support. Widgets send no analytics.

AI generation and sign-in use the AnyMetrics server, not analytics. What that server receives is described in the [Privacy Policy](privacy_policy.md#account-and-ai-generation).

## What is sent

Event names with short technical parameters:

| Event | When | Parameters |
|---|---|---|
| `onboarding_shown` | Onboarding opened | — |
| `onboarding_skipped` | Onboarding closed without adding a metric | — |
| `gallery_opened` | Gallery opened | `entry`: `main` / `onboarding` |
| `metric_added` | A new metric is added | `source`: `gallery` / `custom` / `import` / `onboarding` / `duplicate` / `generate`, `type`, `result_kind`; for gallery items also `gallery_id`, `gallery_group`; for generate also `is_edit` |
| `metric_form_started`, `metric_form_step`, `metric_form_saved`, `metric_form_abandoned` | Creating a custom metric | `step`: `request` / `value` / `display` |
| `metric_request_tested` | Test request in the form | `success`, `error_kind`: `network` / `http` / `parse` / `unknown` |
| `metric_refreshed`, `library_refreshed` | Metrics refreshed | `success`, `error_kind`, `library_size`, `failed_count` |
| `metric_edited`, `metric_deleted` | Metric edited or removed | `type`, `result_kind`, `is_starter` |
| `metric_shared`, `metric_share_cancelled`, `app_link_copied` | Sharing | `include_request`, `includes_file`, `activity` (share target, e.g. Messages) |
| `widget_guide_shown`, `widget_guide_dismissed` | Widget guide | `dont_show_again` |
| `review_shown`, `review_later`, `review_completed`, `review_declined` | Rating prompt | `trigger`, `library_size`, `source` |
| `paywall_viewed` | Top-up / Pro screen opened | `source`, `mode` (`credits` / `subscription`), `is_signed_in`, `balance` |
| `paywall_dismissed` | Paywall closed without a purchase | `source`, `mode` |
| `purchase_started` | StoreKit purchase begins | `product_id`, `kind` (`credits` / `subscription`), `is_member`, `source` |
| `purchase_succeeded` | Purchase verified | `product_id`, `kind`, `credits`, `is_member`, `source`, `value`, `currency`, `transaction_id` |
| `purchase` | Firebase standard purchase (with `purchase_succeeded`) | `value`, `currency`, `transaction_id`, item id |
| `purchase_cancelled`, `purchase_pending`, `purchase_failed` | Purchase not completed | `product_id`, `kind`, `source`; failed also `error_kind` |
| `restore_started`, `restore_completed` | Restore purchases | `source`; completed also `result`: `restored` / `nothing` / `failed` |
| `subscription_manage_opened` | App Store manage subscriptions | `source`: `profile` / `paywall` |
| `subscription_auto_renew_changed` | Auto-renew flipped after account refresh | `from`, `to` |
| `generate_screen_opened` | Generate screen opened | `entry`: `gallery` / `edit_with_ai` / `history` |
| `generate_prompt_submitted` | Prompt or follow-up answer sent | `is_edit`, `is_followup`, `prompt_length` (not the text) |
| `generate_blocked_no_credits` | Generation blocked for balance | `balance`, `required` |
| `generate_completed`, `generate_failed`, `generate_cancelled` | Job finished | `duration_s`, `questions_count` or `error_kind`, `is_edit` |
| `sign_in_started`, `sign_in_completed`, `sign_in_failed` | Sign-in flow | `provider`: `apple` / `google` / `github`; failed also `error_kind` |
| `sign_out`, `account_deleted` | Sign-out / account deletion | — |
| `pro_feature_locked_tapped` | Locked Pro feature tapped | `feature`: `gallery_item` / `analytics` / `history_retention` |
| `metric_analytics_opened`, `metric_history_opened` | Analytics or history sheet opened | — |
| `first_metric_added` | First metric added on this install | `source`, `time_to_first_metric_s` |
| `first_generate` | First generate prompt submitted | `is_edit`, `time_to_first_generate_s` |
| `widget_added` | First time a home-screen widget is detected | — |
| `generate_example_selected` | Example chip tapped | `example_id` |
| `generate_question_shown` | Model asked a follow-up question | `is_edit` |
| `generate_answer_sent` | User answered a follow-up | `prompt_length`, `is_edit` |
| `generate_history_opened` | Generate history opened | — |
| `generate_retry` | Try again after a result/error | — |
| `generate_reset` | Generate new / menu reset | `reason`: `new` / `menu` |
| `paywall_mode_changed` | Credits ↔ Pro tab | `mode`, `source` |
| `paywall_product_selected` | Credit pack selected | `product_id`, `kind`, `source` |
| `paywall_products_failed` | Store products failed to load | `source`, `error_kind` |
| `purchase_recovered` | Unfinished App Store transaction credited | `product_id`, `credits` |
| `app_link_copied` | Share completed via Copy (caption includes App Store link) | — |

Paywall `source` values: `profile`, `profile_pro`, `generate_no_credits`, `gallery_locked`, `analytics`, `history_retention`.

User properties: number of metrics, number of custom metrics, whether onboarding is done, `is_pro`, `subscription_status`, `auto_renew`, `has_paid`, `credits_balance_bucket` (`0` / `1_4` / `5_14` / `15_plus`), `has_widget`.
Firebase also adds its standard data: app version, iOS version, device model, approximate country, and automatic events like `first_open` and `session_start`.

The full list lives in one file — [`AnalyticsEvents.swift`](AnyMetrics/Utils/AnalyticsEvents.swift). Debug builds send nothing. Event data is deleted after 14 months.

Details: [Privacy Policy](privacy_policy.md).
