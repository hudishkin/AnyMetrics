import Foundation

extension Metric: Codable {}
extension RequestData: Codable {}
extension MetricValueFormatter: Codable {}
extension MetricStyle: Codable {}
extension ParseRules: Codable {}

public extension Metric {
    enum CodingKeys: String, CodingKey {
        case extendedCSV
        case id, title, measure, request, type, resultKind, valueKind, result, resultImagePath, resultWithError, refreshFailed, rules, schemaVersion, pipeline, created, updated, style, formatter, author, description, website, interval, widgetDesign, widgetAppearance, pro, lock, access
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decodeIfPresent(UUID.self, forKey: CodingKeys.id)) ?? UUID()
        resultKind = (try? container.decodeIfPresent(MetricResultKind.self, forKey: .resultKind)) ?? .content
        valueKind = (try? container.decodeIfPresent(MetricValueKind.self, forKey: .valueKind)) ?? .auto
        result = (try? container.decodeIfPresent(String.self, forKey: CodingKeys.result)) ?? ""
        resultImagePath = try? container.decodeIfPresent(String.self, forKey: .resultImagePath)
        resultWithError = (try? container.decodeIfPresent(Bool.self, forKey: CodingKeys.resultWithError)) ?? false
        refreshFailed = (try? container.decodeIfPresent(Bool.self, forKey: .refreshFailed)) ?? false
        title = try container.decode(String.self, forKey: CodingKeys.title)
        measure = try container.decode(String.self, forKey: CodingKeys.measure)
        request = try container.decodeIfPresent(RequestData.self, forKey: CodingKeys.request)
        type = try container.decode(TypeMetric.self, forKey: CodingKeys.type)
        rules = try container.decodeIfPresent(ParseRules.self, forKey: CodingKeys.rules)
        schemaVersion = (try? container.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? 1
        // Missing on the released app. Advanced rules already imply the new parser.
        if type == .csv, schemaVersion >= 2, rules?.record == nil, rules?.textPart == nil {
            legacyCSV = (try? container.decode(Bool.self, forKey: .extendedCSV)) != true
        }
        pipeline = try? container.decodeIfPresent(TransformPipeline.self, forKey: .pipeline)
        created = (try? container.decodeIfPresent(Date.self, forKey: CodingKeys.created)) ?? Date()
        updated = try? container.decodeIfPresent(Date.self, forKey: CodingKeys.updated)
        formatter = (try container.decodeIfPresent(MetricValueFormatter?.self, forKey: CodingKeys.formatter)) ?? .default
        author = try container.decodeIfPresent(String.self, forKey: CodingKeys.author)
        description = try container.decodeIfPresent(String.self, forKey: CodingKeys.description)
        website = try container.decodeIfPresent(URL.self, forKey: CodingKeys.website)
        interval = try? container.decodeIfPresent(Int.self, forKey: CodingKeys.interval)
        if let design = try? container.decodeIfPresent(WidgetDesign.self, forKey: CodingKeys.widgetDesign) {
            widgetDesign = design
        } else if let legacyDesign = try? container.decodeIfPresent(String.self, forKey: CodingKeys.widgetDesign) {
            widgetDesign = WidgetDesign.migrated(fromLegacyRawValue: legacyDesign)
        }
        widgetAppearance = try? container.decodeIfPresent(WidgetAppearance.self, forKey: .widgetAppearance)
        let access = try? container.decodeIfPresent(String.self, forKey: .access)
        pro = (try? container.decodeIfPresent(Bool.self, forKey: .pro)) == true || access == "pro"
        lock = (try? container.decodeIfPresent(Bool.self, forKey: .lock)) == true
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(resultKind, forKey: .resultKind)
        if valueKind != .auto {
            try container.encode(valueKind, forKey: .valueKind)
        }
        try container.encode(result, forKey: .result)
        try container.encodeIfPresent(resultImagePath, forKey: .resultImagePath)
        try container.encode(resultWithError, forKey: .resultWithError)
        try container.encode(refreshFailed, forKey: .refreshFailed)
        try container.encode(measure, forKey: .measure)
        try container.encodeIfPresent(request, forKey: .request)
        try container.encode(type, forKey: .type)
        try container.encodeIfPresent(rules, forKey: .rules)
        if schemaVersion > 1 {
            try container.encode(schemaVersion, forKey: .schemaVersion)
            if type == .csv && !legacyCSV {
                try container.encode(true, forKey: .extendedCSV)
            }
        }
        try container.encodeIfPresent(pipeline, forKey: .pipeline)
        try container.encode(created, forKey: .created)
        try? container.encodeIfPresent(updated, forKey: .updated)
        try? container.encodeIfPresent(formatter, forKey: .formatter)
        try? container.encodeIfPresent(author, forKey: .author)
        try? container.encodeIfPresent(description, forKey: .description)
        try? container.encodeIfPresent(website, forKey: .website)
        try? container.encodeIfPresent(interval, forKey: .interval)
        try container.encodeIfPresent(widgetDesign, forKey: .widgetDesign)
        try container.encodeIfPresent(widgetAppearance, forKey: .widgetAppearance)
        // Gallery-only flags. Dashboard and Personal storage omit them.
    }
}

public extension RequestData {
    enum CodingKeys: String, CodingKey {
        case headers, method, url, timeout, requestBody
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        headers = (try? container.decodeIfPresent([String: String].self, forKey: .headers)) ?? [:]
        method = try container.decode(String.self, forKey: .method)
        url = try container.decode(URL.self, forKey: .url)
        timeout = try? container.decodeIfPresent(Double.self, forKey: .timeout)
        requestBody = try? container.decodeIfPresent(String.self, forKey: .requestBody)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(self.headers, forKey: .headers)
        try container.encode(self.method, forKey: .method)
        try container.encode(self.url, forKey: .url)
        try? container.encodeIfPresent(self.timeout, forKey: .timeout)
        try? container.encodeIfPresent(self.requestBody, forKey: .requestBody)
    }
}

public extension MetricValueFormatter {
    enum CodingKeys: String, CodingKey {
        case format, length, fraction
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        format = (try? container.decodeIfPresent(MetricFormatterType.self, forKey: .format)) ?? .none
        length = try? container.decodeIfPresent(Int.self, forKey: .length)
        fraction = try? container.decodeIfPresent(Int.self, forKey: .fraction)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(self.length, forKey: .length)
        try container.encode(self.format, forKey: .format)
        try container.encode(self.fraction, forKey: .fraction)
    }
}

public extension MetricStyle {
    enum CodingKeys: String, CodingKey {
        case symbol, hexColor, imageURL
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        imageURL = try? container.decodeIfPresent(URL.self, forKey: .imageURL)
        hexColor = try? container.decodeIfPresent(String.self, forKey: .hexColor)
        symbol = (try? container.decodeIfPresent(String.self, forKey: .symbol)) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try? container.encodeIfPresent(self.symbol, forKey: .symbol)
        try? container.encodeIfPresent(self.hexColor, forKey: .hexColor)
        try? container.encodeIfPresent(self.imageURL, forKey: .imageURL)
    }
}

public extension ParseRules {
    enum CodingKeys: String, CodingKey {
        case parseRules, type, value, caseSensitive, record, textPart
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        record = try container.decodeIfPresent(RecordMatch.self, forKey: .record)
        textPart = try container.decodeIfPresent(TextPart.self, forKey: .textPart)
        parseRules = try? container.decodeIfPresent(String.self, forKey: .parseRules)
        type = (try? container.decodeIfPresent(ParseRules.RuleType.self, forKey: .type)) ?? .none
        value = try? container.decodeIfPresent(String.self, forKey: .value)
        caseSensitive = (try? container.decodeIfPresent(Bool.self, forKey: .caseSensitive)) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(record, forKey: .record)
        try container.encodeIfPresent(textPart, forKey: .textPart)
        try container.encode(self.caseSensitive, forKey: .caseSensitive)
        try container.encode(self.parseRules ?? "", forKey: .parseRules)
        try container.encode(self.value ?? "", forKey: .value)
        try container.encode(self.type, forKey: .type)
    }
}
