<p align="center">
  <img src="preview.jpg" alt="AnyMetrics — HTTP endpoints as home screen widgets" width="720" />
</p>

<h1 align="center">AnyMetrics</h1>

<p align="center">
  <strong>Any HTTP endpoint → a live widget on your iPhone.</strong>
</p>

<p align="center">
  Point AnyMetrics at a REST API, JSON service, or web page.<br />
  Extract the value you care about. Pin it to your Home Screen.<br />
  No code. No ads.
</p>

<p align="center">
  <a href="https://apps.apple.com/us/app/anymetrics/id1609900961">
    <img src="appstore.png" alt="Download on the App Store" height="40" />
  </a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS-16%2B-black" alt="iOS 16+" />
  <img src="https://img.shields.io/badge/price-Free-brightgreen" alt="Free" />
  <img src="https://img.shields.io/badge/ads-None-lightgrey" alt="No ads" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/languages-EN%20%7C%20RU-orange" alt="English & Russian" />
</p>

---

## Why AnyMetrics?

Your APIs already know what’s happening — uptime, deploys, stars, downloads, CI status.  
AnyMetrics turns that into a glanceable Home Screen widget.

| Without AnyMetrics | With AnyMetrics |
|---|---|
| Open dashboards, refresh pages, dig through JSON | One number, always on your Home Screen |
| Custom scripts / scrapers / bots | Configure once in the app |
| Another SaaS to pay for | Free, open source, runs on-device |
| Hand your API keys to a third-party service | Keys stay on your iPhone — requests go straight to your endpoint |

---

## How it works

```
1. Request   →  URL, method, headers, body
2. Extract   →  DocumentPath (JSON/CSV/XML/feeds), CSS selector (HTML), or HTTP status
3. Widget    →  Pin it to your Home or Lock Screen. It refreshes on schedule.
```

That’s it. Three steps from endpoint to widget.

---

## What people monitor

- Server uptime & API health
- CI/CD from GitHub, GitLab, Jenkins
- Response times, error rates, deploy status
- Download counts, repo stars, any JSON field
- Scraped values from public HTML pages

---

## Features

| | |
|---|---|
| **Custom HTTP** | `GET`, `POST`, `PUT`, `DELETE`, `HEAD` with custom headers and body |
| **DocumentPath** | Filter, select and aggregate JSON, CSV, XML, RSS and Atom data. Match a unique row by key or date. |
| **HTML parsing** | CSS selectors return the text of the last matching element |
| **Text extraction** | Read a version or a leading number from a field or an HTML element |
| **Status checks** | Endpoint health at a glance: `2xx` = OK, or OK when the response equals / contains a value |
| **Refresh schedule** | Every 15 min, 30 min, 1, 3, 6 or 12 hours — or let iOS decide |
| **Widgets** | Home Screen (small, medium) and Lock Screen (circular, rectangular, inline) |
| **Widget design** | Glass, Card and Plain presets; custom background (color, gradient, photo), fonts, colors and layout |
| **Value formatting** | Currency, length trimming, and more |
| **Gallery** | Ready-made metrics from the [community](https://github.com/hudishkin/AnyMetricsGallery) — one tap to add |
| **AI generation** | Describe what you want to track; the assistant finds a public source and builds the metric. Needs sign-in (Apple, Google or GitHub); free attempts, then credits |
| **Share / Import / Export** | Share a metric as an image + JSON file; import metrics from teammates |
| **Languages** | English and Russian |

---

## Privacy

Your metrics and API keys stay on your iPhone — requests go straight to your endpoint, with no AnyMetrics server in between. The app sends anonymous usage events and crash reports, never your URLs, headers or values.

AI generation is the one feature that uses an AnyMetrics server. It receives your sign-in, the description you type and your answers — never your saved metrics or their keys. It is optional; everything else works without an account.

[What exactly is collected](ANALYTICS.md) · [Privacy Policy](privacy_policy.md)

---

## Parsing rules

Use **DocumentPath** for JSON, CSV, XML, RSS and Atom. The parser converts tables and feeds to JSON before following the path. Use a **CSS selector** for HTML. Both support a final text extraction step. Store the complete expression in `rules.parseRules`.

### DocumentPath (JSON)

Navigate with a **dot-separated path**.

#### Basic navigation

```json
{
  "data": {
    "items": ["apple", "google", "facebook"]
  }
}
```

| Rule | Result | |
|---|---|---|
| `data.items.1` | `google` | Array index |
| `data.items.0` | `apple` | First element |

#### Quoted keys

Double quotes keep a key such as `"foo.bar"` in one segment. Double a literal `"` inside a quoted key. Quoting does not disable operators such as `*count`. A numeric segment selects an index in an array or a key in an object.

```json
{
  "Price (USD)": 12.5,
  "foo.bar": "nested"
}
```

| Rule | Result |
|---|---|
| `"Price (USD)"` | `12.5` |
| `"foo.bar"` | `nested` |

#### Aggregates

```json
{
  "users": [
    { "name": "Alice", "age": 25 },
    { "name": "Bob", "age": 30 },
    { "name": "Charlie", "age": 35 }
  ]
}
```

| Op | Meaning | Example | Result |
|---|---|---|---|
| `*+` | Sum | `users.*+.age` | `90` |
| `*avg` | Average | `users.*avg.age` | `30` |
| `*min` | Minimum | `users.*min.age` | `25` |
| `*max` | Maximum | `users.*max.age` | `35` |

#### Selectors

| Op | Meaning | Example | Result |
|---|---|---|---|
| `*first` | First element | `users.*first.name` | `Alice` |
| `*last` | Last element | `users.*last.name` | `Charlie` |
| `*count` | Count | `users.*count` | `3` |

#### Filters

Write a filter as `*[field<op>value]`.

```json
{
  "servers": [
    { "name": "s1", "status": "online", "cpu": 45 },
    { "name": "s2", "status": "offline", "cpu": 90 },
    { "name": "s3", "status": "online", "cpu": 72 }
  ]
}
```

| Op | Meaning | Example | Result |
|---|---|---|---|
| `=` | Equal | `servers.*[status=online].*count` | `2` |
| `!=` | Not equal | `servers.*[status!=offline].*count` | `2` |
| `>` | Greater | `servers.*[cpu>50].*count` | `2` |
| `<` | Less | `servers.*[cpu<80].*+.cpu` | `117` |
| `>=` | ≥ | `servers.*[cpu>=72].*avg.cpu` | `81` |
| `<=` | ≤ | `servers.*[cpu<=45].*first.name` | `s1` |

#### Chain them

You can combine filters, selectors and aggregates in a single path.

```text
servers.*[status=online].*avg.cpu   →  58
servers.*[cpu>50].*last.name        →  s3
servers.*[status=online].*max.cpu   →  72
```

#### Selecting exactly one record

Use `*[field=value].*one` when a row's position can change. Each refresh must find exactly one row with the matching string. The comparison is case-sensitive and does not convert numbers to strings. Missing or duplicate matches fail the lookup. Use `*first` when the first of several matches is the intended result.

```json
{
  "rates": [
    { "currency": "USD", "rate": 1 },
    { "currency": "EUR", "rate": 0.93 }
  ]
}
```

```text
rates.*[currency=EUR].*one.rate   →  0.93
```

A path can contain one `*one` immediately after an equality filter. The field can be up to four keys deep. Quote a key or value containing special characters. For a date stored as `YYYY-MM-DD`, `@today(zone)` uses the calendar date in the given time zone at each refresh. Quote `"@today(UTC)"` to match that literal string.

```text
rows.*[detail.code=A].*one.price
rows.*["series.id"="A.2"].*one.value
days.*[date=@today(Europe/Paris)].*one.high
```

### CSV

CSV becomes `{ "rows": [ { <header>: <cell>, ... }, ... ] }`. Empty headers become `columnN`. Duplicate headers get `_2`, `_3`, … suffixes. The extended CSV reader detects commas, semicolons and tabs, handles quoted multiline cells and can skip introductory lines before the header. Previously saved tables keep their original parsing mode.

```csv
name,Price (USD)
a,10
b,30
```

The resulting JSON looks like this.

```json
{
  "rows": [
    { "name": "a", "Price (USD)": "10" },
    { "name": "b", "Price (USD)": "30" }
  ]
}
```

| Rule | Result |
|---|---|
| `rows.0.name` | `a` |
| `rows.1."Price (USD)"` | `30` |
| `rows.*[name=b].*one."Price (USD)"` | `30` |
| `rows.*count` | `2` |
| `rows.*+."Price (USD)"` | `40` |

### RSS / Atom

Feeds become `{ "items": [ ... ] }` with normalized fields: `title`, `link`, `publishedAt`, `id`, `summary`.

| Rule | Result |
|---|---|
| `items.0.title` | first item title |
| `items.*count` | number of items |
| `items.*first.link` | first item link |

### XML

Generic XML becomes `{ "root": <tree> }`. Attributes live under `@attributes` and character data under `#text`. Repeated sibling tags become arrays.

```xml
<catalog>
  <book id="b1">Hello</book>
  <book id="b2">World</book>
</catalog>
```

| Rule | Result |
|---|---|
| `root.catalog.book.0.@attributes.id` | `b1` |
| `root.catalog.book.1.#text` | `World` |
| `root.catalog.book.*[@attributes.id=b2].*one.#text` | `World` |

Prefer the dedicated RSS / Atom metric types when the body is a feed.

### HTML

The selector runs on the downloaded HTML without executing JavaScript. It returns the normalized text of the last matching element. Use a specific selector to target a single value.

```text
div a.link
#price
span.value
```

For a table with a label in the first column and a value in the second, the following pattern requires one matching cell and an exact, case-insensitive label match. A row labeled `Lima Norte` cannot supply the value for `Lima`.

```text
table tr:has(td:nth-child(1):contains(Lima)) > td:nth-child(2)
```

### Extracting a value from text

Append one operation after a space, a pipe and another space. Extraction runs before formatting and before any `equal` or `contains` check. A missing or ambiguous value fails the lookup.

```text
#release | version                                →  2.4.1 from "Release v2.4.1"
rows.*[detail.code=A].*one.price | leadingNumber  →  -12.5 from "-12.5 kg"
```

- `version` extracts a single `major.minor.patch` with an optional `v` or `V` prefix. A prerelease such as `1.2.3-beta` or text with two versions fails the lookup.
- `leadingNumber` extracts a signed or unsigned integer or decimal at the start of the text. Whitespace and a non-digit label must follow the number.

### Compatibility

Starting with iOS app 4.4.0, `*one` and text extraction work on content metrics with `schemaVersion` 2 and no transformation pipeline. Exports that need these operations or extended CSV use file format `0.3`. Other exports keep format `0.2`. The app can still import older `0.1` and `0.2` files.

---

## FAQ

**How often does the widget update?**
You pick an interval (15 min – 12 h) or let iOS decide. iOS treats the interval as a request, not a guarantee: it may delay updates to save battery, especially when the phone is idle or in Low Power Mode. Open the app to refresh immediately.

**Does it work with plain `http://`?**
Yes, plain HTTP is allowed. Self-signed HTTPS certificates are not supported.

**Can I extract an HTML attribute (e.g. `href`)?**
Not yet — HTML rules return the text of the last matching element.

**Where are my API keys stored?**
Only on your device, together with the rest of the metric. See [Privacy & analytics](ANALYTICS.md).

---

## Contributing

- **Add a metric to the Gallery** — open a pull request in [AnyMetricsGallery](https://github.com/hudishkin/AnyMetricsGallery).
- **Report a bug or request a feature** — [open an issue](https://github.com/hudishkin/AnyMetrics/issues) or write to [anymetrics.app@gmail.com](mailto:anymetrics.app@gmail.com).
- **Code** — pull requests are welcome. See [Build from source](#build-from-source).

---

## Links

- [App Store](https://apps.apple.com/us/app/anymetrics/id1609900961)
- [Community Gallery](https://github.com/hudishkin/AnyMetricsGallery) — ready-made metrics from the community
- [Privacy Policy](privacy_policy.md)

---

## Build from source

**Requirements:** iOS 16.0+, Xcode 15+, [Tuist](https://tuist.io). The Tuist version is pinned in [`mise.toml`](mise.toml); with [mise](https://mise.jdx.dev) run `mise install`.

```bash
cp generate.example.sh generate.sh   # optional: your team, API and sign-in ids, ignored by git
./generate.sh                         # or: tuist install && tuist generate
```

Open the generated workspace in Xcode and run. Run unit tests with the `AnyMetrics` scheme (`AnyMetricsTests` target).

### Running a fork

Widgets, metrics and the Gallery work as is. A few things are tied to the AnyMetrics App Store app and need your own setup. The `TUIST_*` variables go into `generate.sh`:

| What | Where | Notes |
|---|---|---|
| Signing team | `TUIST_TEAM_ID` | Bundle id and App Group (`group.anymetrics.app`) are in [`Project.swift`](Project.swift) and the entitlements; change them for your team |
| Firebase | `AnyMetrics/GoogleService-Info.plist` | Replace with your project's file. Debug builds send no analytics |
| Builder API (AI generation) | `TUIST_BUILDER_API_URL` | Not in this repository. Contract: [docs/builder-api.md](docs/builder-api.md). Defaults to `http://127.0.0.1:3000`; Debug builds can switch servers in the Dev Menu |
| Sign in with Apple | Capability in `AnyMetrics.entitlements` | Needs a team that has it enabled |
| Sign in with Google | `TUIST_GOOGLE_CLIENT_ID` | Empty by default; the button reports "not set up" |
| Sign in with GitHub | `TUIST_GITHUB_CLIENT_ID` | Empty by default. Use your OAuth app with the `anymetrics://callback` redirect |
| Credits (StoreKit) | [`CreditProducts.swift`](AnyMetrics/Service/Store/CreditProducts.swift) | Products `app.anymetrics.credits.{5,15,40}` and Pro-discounted `*.member` variants must exist in App Store Connect and on your server |

---

## License

[MIT](LICENSE)
