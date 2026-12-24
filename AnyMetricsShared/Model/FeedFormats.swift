import Foundation

/// Converts CSV / RSS / Atom / XML bodies into JSON-compatible structures so
/// DocumentPath parseRules and TransformPipeline can run unchanged.
///
/// Canonical projections (DocumentPath roots):
/// - CSV → `{ "rows": [ { <header>: <cell>, ... }, ... ] }`
/// - RSS / Atom → `{ "items": [ { title, link, publishedAt, id, summary }, ... ] }`
/// - XML → `{ "root": <elementTree> }` where attributes live under `@attributes`
///   and character data under `#text`; repeated sibling tags become arrays.
///
/// Line for line the same algorithm as the server's `feeds.ts`, which validates metrics
/// before they reach the device. Keep both in step.
public enum FeedFormats {
    public enum Kind: String, Sendable {
        case csv, rss, atom, xml
    }

    /// Detect format from MIME or body sniffing.
    public static func detect(data: Data, contentType: String? = nil, url: URL? = nil, legacyCSV: Bool = false) -> Kind? {
        let mime = (contentType ?? "").lowercased()
        let trimmed = jsTrimStart(String(decoding: data, as: UTF8.self)) as NSString
        let head = trimmed.substring(to: min(400, trimmed.length))
        if !legacyCSV {
            if matches(htmlDocument, head) { return nil }
            if head.hasPrefix("<") {
                if matches(rssTag, head) { return .rss }
                if matches(feedTag, head) { return .atom }
                return mime.contains("html") ? nil : .xml
            }
            if mime.contains("csv") || mime.contains("tab-separated-values")
                || ["csv", "tsv"].contains(url?.pathExtension.lowercased() ?? "") { return .csv }
            if mime.contains("rss") { return .rss }
            if mime.contains("atom") { return .atom }
            if mime.contains("xml") { return .xml }
            return tableLayout(trimmed as String) == nil ? nil : .csv
        }
        if mime.contains("csv") || url?.pathExtension.lowercased() == "csv" { return .csv }
        if mime.contains("rss") || matches(rssTag, head) { return .rss }
        if mime.contains("atom") || matches(feedTag, head) { return .atom }
        if mime.contains("xml")
            || head.hasPrefix("<?xml")
            || head.hasPrefix("<") && !head.lowercased().hasPrefix("<!doctype html") && !matches(htmlTag, head) {
            if matches(rssTag, head) { return .rss }
            if matches(feedTag, head) { return .atom }
            return .xml
        }
        if looksLikeCSV(head) { return .csv }
        return nil
    }

    /// Parse body into JSON `Data` (`{ "rows": [...] }` for CSV, `{ "items": [...] }` for feeds).
    public static func jsonData(from data: Data, kind: Kind, legacyCSV: Bool = false) throws -> Data {
        let object = try jsonObject(from: data, kind: kind, legacyCSV: legacyCSV)
        return try JSONSerialization.data(withJSONObject: object, options: [])
    }

    /// Bytes decode as UTF-8 with replacement, like the server's `Buffer.toString("utf8")`.
    public static func jsonObject(from data: Data, kind: Kind, legacyCSV: Bool = false) throws -> [String: Any] {
        let text = String(decoding: data, as: UTF8.self)
        switch kind {
        case .csv:
            return ["rows": legacyCSV ? parseLegacyCSV(text) : parseCSV(text).rows]
        case .rss, .atom:
            return ["items": parseFeedItems(text, kind: kind)]
        case .xml:
            return ["root": parseXMLTree(text).json]
        }
    }

    // MARK: - Text helpers

    private static let rssTag = try! NSRegularExpression(pattern: "<rss(?![A-Za-z0-9_])", options: .caseInsensitive)
    private static let feedTag = try! NSRegularExpression(pattern: "<feed(?![A-Za-z0-9_])", options: .caseInsensitive)
    private static let htmlDocument = try! NSRegularExpression(
        pattern: #"^<(?:!doctype\s+html|html|head|body|div|span|table|section|article|main|p|script|a|header|footer|nav|ul|ol|form|meta|title|h[1-6])\b"#,
        options: .caseInsensitive
    )
    private static let blankAfterMetadata = try! NSRegularExpression(pattern: #"^[^\r\n]*\r?\n[ \t]*\r?\n"#)
    private static let htmlTag = try! NSRegularExpression(pattern: "^<html(?![A-Za-z0-9_])", options: .caseInsensitive)

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    /// JavaScript `String.prototype.trim` whitespace; differs from `.whitespacesAndNewlines`.
    private static let jsWhitespace = CharacterSet(charactersIn:
        "\t\n\u{0B}\u{0C}\r \u{A0}\u{1680}\u{2000}\u{2001}\u{2002}\u{2003}\u{2004}\u{2005}\u{2006}\u{2007}\u{2008}\u{2009}\u{200A}\u{2028}\u{2029}\u{202F}\u{205F}\u{3000}\u{FEFF}")

    private static func jsTrim(_ text: String) -> String {
        text.trimmingCharacters(in: jsWhitespace)
    }

    private static func jsTrimStart(_ text: String) -> String {
        let scalars = text.unicodeScalars
        guard let start = scalars.firstIndex(where: { !jsWhitespace.contains($0) }) else { return "" }
        return String(scalars[start...])
    }

    // MARK: - CSV

    // Keep only one logical record in flight. A newline inside double
    // quotes belongs to the field, including both scalars of CRLF.
    @discardableResult
    private static func scanCSV(
        _ text: String, separator: Unicode.Scalar, emit: ([String]) -> Bool
    ) -> Bool {
        var multiline = false
        var cells = [String]()
        var field = String.UnicodeScalarView()
        var quoted = false
        var started = false
        let chars = text.unicodeScalars
        var i = chars.startIndex
        if chars.first == "\u{FEFF}" { chars.formIndex(after: &i) }
        while i < chars.endIndex {
            let ch = chars[i]
            chars.formIndex(after: &i)
            if quoted {
                if ch != "\"" {
                    if !multiline && CharacterSet.newlines.contains(ch) { multiline = true }
                    field.append(ch)
                } else if i < chars.endIndex, chars[i] == "\"" {
                    field.append(ch)
                    chars.formIndex(after: &i)
                } else { quoted = false }
            } else if ch == separator {
                cells.append(String(field))
                field = .init()
                started = false
            } else if CharacterSet.newlines.contains(ch) {
                if started || !cells.isEmpty {
                    cells.append(String(field))
                    if !emit(cells) { return multiline }
                    cells.removeAll(keepingCapacity: true)
                    field = .init()
                    started = false
                }
                if ch == "\r", i < chars.endIndex, chars[i] == "\n" { chars.formIndex(after: &i) }
            } else {
                if !started && ch == "\"" { quoted = true } else { field.append(ch) }
                started = true
            }
        }
        if started || !cells.isEmpty { cells.append(String(field)); _ = emit(cells) }
        return multiline
    }

    private static func tableLayout(_ text: String) -> (separator: Unicode.Scalar, skip: Int)? {
        let sample = String(decoding: text.utf16.prefix(64_000), as: UTF16.self)
        var best: (separator: Unicode.Scalar, skip: Int)?
        var bestScore = 0.0
        for separator in ",;\t".unicodeScalars where sample.unicodeScalars.contains(separator) {
            var rows = [[String]]()
            scanCSV(sample, separator: separator) { row in
                rows.append(row)
                return rows.count < 32
            }
            guard rows.count >= 2 else { continue }
            for skip in 0..<min(16, rows.count - 1) {
                let header = rows[skip]
                let width = header.count
                guard width >= 2 else { continue }
                let following = rows.dropFirst(skip + 1).prefix(15)
                let hits = following.filter { $0.count == width }.count
                guard hits * 2 >= following.count else { continue }
                if skip > 0 {
                    guard width <= 512, rows.prefix(skip).allSatisfy({ $0.count < width }),
                          hits >= 2, following.prefix(2).allSatisfy({ $0.count == width }) else { continue }
                    if skip == 1, rows[0].count > 1,
                       rows[0].allSatisfy({ $0.range(of: #"^\s*\p{L}[\p{L}0-9 _-]*\s*$"#, options: .regularExpression) != nil }),
                       !matches(blankAfterMetadata, sample) { continue }
                    let names = header.map { jsTrim($0).lowercased() }
                    guard Set(names).count == width, names.allSatisfy({
                        $0.utf16.count <= 128 && $0.rangeOfCharacter(from: .letters) != nil
                    }) else { continue }
                }
                let score = Double(hits) / Double(following.count) * 100 + Double(min(width, 20)) - Double(skip) / 100
                if score > bestScore { bestScore = score; best = (separator, skip) }
            }
        }
        return best
    }

    static func parseCSV(_ text: String) -> (rows: [[String: String]], requiresExtendedCSV: Bool) {
        let layout = tableLayout(text) ?? (separator: ",", skip: 0)
        var skip = layout.skip
        var headers = [String]()
        var rows = [[String: String]]()
        var maxRows = 0
        var exceeded = false
        let multiline = scanCSV(text, separator: layout.separator) { cells in
            if skip > 0 { skip -= 1; return true }
            if headers.isEmpty {
                headers = uniquedCSVHeaders(cells)
                maxRows = 16_000_000 / headers.reduce(0) { $0 + $1.utf16.count + 8 }
                return true
            }
            guard rows.count < maxRows else { exceeded = true; return false }
            var row = [String: String](minimumCapacity: headers.count)
            for (i, header) in headers.enumerated() {
                row[header] = i < cells.count ? cells[i] : ""
            }
            rows.append(row)
            return true
        }
        return (exceeded ? [] : rows, layout.separator != "," || layout.skip > 0 || multiline)
    }

    private static func lines(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map(String.init)
    }

    private static func parseLegacyCSV(_ text: String) -> [[String: String]] {
        let lines = lines(text)
        guard let headerLine = lines.first else { return [] }
        let headers = uniquedCSVHeaders(splitCSVLine(headerLine))
        guard !headers.isEmpty else { return [] }
        return lines.dropFirst().map { line in
            let cells = splitCSVLine(line)
            var row: [String: String] = [:]
            for (index, header) in headers.enumerated() {
                row[header] = index < cells.count ? cells[index] : ""
            }
            return row
        }
    }

    /// Empty headers become `columnN`; duplicates get `_2`, `_3`, … suffixes.
    static func uniquedCSVHeaders(_ raw: [String]) -> [String] {
        var seen: [String: Int] = [:]
        return raw.enumerated().map { index, header in
            let trimmed = jsTrim(header)
            let base = trimmed.isEmpty ? "column\(index)" : trimmed
            let count = seen[base, default: 0]
            seen[base] = count + 1
            return count == 0 ? base : "\(base)_\(count + 1)"
        }
    }

    private static func splitCSVLine(_ line: String) -> [String] {
        var cells: [String] = []
        var current = String.UnicodeScalarView()
        var inQuotes = false
        let scalars = Array(line.unicodeScalars)
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            if scalar == "\"" {
                if inQuotes, index + 1 < scalars.count, scalars[index + 1] == "\"" {
                    current.append("\"")
                    index += 2
                    continue
                }
                inQuotes.toggle()
                index += 1
                continue
            }
            if scalar == ",", !inQuotes {
                cells.append(String(current))
                current = String.UnicodeScalarView()
                index += 1
                continue
            }
            current.append(scalar)
            index += 1
        }
        cells.append(String(current))
        return cells
    }

    private static func looksLikeCSV(_ head: String) -> Bool {
        let first = lines(head).first { !jsTrim($0).isEmpty } ?? ""
        return first.contains(",") && !first.contains("<")
    }

    // MARK: - Feeds

    private static func parseFeedItems(_ text: String, kind: Kind) -> [[String: String]] {
        let tree = parseXMLTree(text)
        let tag = kind == .rss ? "item" : "entry"
        return collect(tag, in: tree).map { node in
            [
                "title": childText(node, "title") ?? "",
                "link": childText(node, "link") ?? attribute("href", ofChild: "link", in: node) ?? "",
                "publishedAt": childText(node, "pubDate")
                    ?? childText(node, "published")
                    ?? childText(node, "updated")
                    ?? "",
                "id": childText(node, "guid") ?? childText(node, "id") ?? "",
                "summary": childText(node, "description") ?? childText(node, "summary") ?? "",
            ]
        }
    }

    private static func collect(_ name: String, in node: XMLNode, depth: Int = 0) -> [XMLNode] {
        guard depth <= maxXMLDepth else { return [] }
        var out: [XMLNode] = []
        for (key, value) in node.entries {
            if key == name {
                switch value {
                case .node(let child): out.append(child)
                case .list(let items):
                    for case .node(let child) in items { out.append(child) }
                case .text: break
                }
            }
            switch value {
            case .node(let child): out.append(contentsOf: collect(name, in: child, depth: depth + 1))
            case .list(let items):
                for case .node(let child) in items { out.append(contentsOf: collect(name, in: child, depth: depth + 1)) }
            case .text: break
            }
        }
        return out
    }

    private static func childText(_ node: XMLNode, _ name: String) -> String? {
        switch node[name] {
        case .text(let text): return text
        case .node(let child):
            if case .text(let text) = child["#text"] { return text }
            return nil
        default: return nil
        }
    }

    private static func attribute(_ name: String, ofChild child: String, in node: XMLNode) -> String? {
        guard case .node(let element) = node[child],
              case .node(let attributes) = element["@attributes"],
              case .text(let value) = attributes[name] else { return nil }
        return value
    }

    // MARK: - XML

    private indirect enum XMLValue {
        case text(String)
        case node(XMLNode)
        case list([XMLValue])

        var json: Any {
            switch self {
            case .text(let text): return text
            case .node(let node): return node.json
            case .list(let items): return items.map(\.json)
            }
        }
    }

    /// Keeps insertion order, which decides the order of collected feed items.
    private final class XMLNode {
        private(set) var keys: [String] = []
        private var values: [String: XMLValue] = [:]

        subscript(key: String) -> XMLValue? {
            get { values[key] }
            set {
                if values[key] == nil { keys.append(key) }
                values[key] = newValue
            }
        }

        var entries: [(String, XMLValue)] { keys.map { ($0, values[$0]!) } }
        var json: [String: Any] { values.mapValues(\.json) }
    }

    private enum XMLToken {
        case open(String, XMLNode)
        case close(String)
        case text(String)
    }

    private static let maxXMLDepth = 32
    private static let maxXMLStack = 64
    private static let maxXMLChars = 1_000_000

    /// Lenient tokenizer: unknown entities, bare `&` and unbalanced tags never fail the parse.
    private static func parseXMLTree(_ body: String) -> XMLNode {
        let source = body as NSString
        let bounded = source.length > maxXMLChars ? source.substring(to: maxXMLChars) : body
        var stack: [XMLNode] = [XMLNode()]
        var texts: [String] = [""]
        var overflowDepth = 0

        for token in tokenizeXML(bounded) {
            switch token {
            case .open(_, let attributes):
                if stack.count >= maxXMLStack {
                    overflowDepth += 1
                    continue
                }
                let node = XMLNode()
                if !attributes.keys.isEmpty { node["@attributes"] = .node(attributes) }
                stack.append(node)
                texts.append("")
            case .text(let value):
                if overflowDepth > 0 { continue }
                texts[texts.count - 1] += value
            case .close(let name):
                if overflowDepth > 0 {
                    overflowDepth -= 1
                    continue
                }
                guard let node = stack.popLast() else { continue }
                let text = jsTrim(texts.popLast() ?? "")
                if !text.isEmpty, node["#text"] == nil { node["#text"] = .text(text) }
                let value = simplify(node)
                guard let parent = stack.last else {
                    let root = XMLNode()
                    root[name] = value
                    return root
                }
                switch parent[name] {
                case nil: parent[name] = value
                case .list(let items): parent[name] = .list(items + [value])
                case let existing?: parent[name] = .list([existing, value])
                }
            }
        }
        return stack.first ?? XMLNode()
    }

    private static func simplify(_ node: XMLNode) -> XMLValue {
        if node.keys == ["#text"], let text = node["#text"] { return text }
        if node.keys.isEmpty { return .text("") }
        return .node(node)
    }

    private static let tokenPattern = try! NSRegularExpression(
        pattern: #"<!--[\s\S]*?-->|<!\[CDATA\[([\s\S]*?)\]\]>|<\?[\s\S]*?\?>|<!DOCTYPE[\s\S]*?>|</([^ \t\r\n>]+)[ \t\r\n]*>|<([^ \t\r\n>/]+)([^>]*)/?>|([^<]+)"#,
        options: .caseInsensitive
    )
    private static let doctypePrefix = try! NSRegularExpression(pattern: "^<!DOCTYPE", options: .caseInsensitive)
    private static let selfClosingSuffix = try! NSRegularExpression(pattern: #"/[ \t\r\n]*>$"#)
    private static let attributePattern = try! NSRegularExpression(
        pattern: #"([^ \t\r\n=]+)[ \t\r\n]*=[ \t\r\n]*(?:"([^"]*)"|'([^']*)')"#
    )
    private static let entityPattern = try! NSRegularExpression(
        pattern: "&(#[0-9]+|#[xX][0-9a-fA-F]+|lt|gt|amp|quot|apos);"
    )

    private static func tokenizeXML(_ body: String) -> [XMLToken] {
        let source = body as NSString
        func group(_ match: NSTextCheckingResult, _ index: Int) -> String? {
            let range = match.range(at: index)
            return range.location == NSNotFound ? nil : source.substring(with: range)
        }
        var tokens: [XMLToken] = []
        for match in tokenPattern.matches(in: body, range: NSRange(location: 0, length: source.length)) {
            let raw = source.substring(with: match.range)
            if raw.hasPrefix("<!--") || raw.hasPrefix("<?") || matches(doctypePrefix, raw) { continue }
            if let cdata = group(match, 1) {
                tokens.append(.text(cdata))
            } else if let name = group(match, 2) {
                tokens.append(.close(localName(name)))
            } else if let rawName = group(match, 3) {
                let name = localName(rawName)
                tokens.append(.open(name, parseAttributes(group(match, 4) ?? "")))
                if matches(selfClosingSuffix, raw) { tokens.append(.close(name)) }
            } else if let text = group(match, 5) {
                tokens.append(.text(decodeEntities(text)))
            }
        }
        return tokens
    }

    private static func localName(_ name: String) -> String {
        name.components(separatedBy: ":").last ?? name
    }

    private static func parseAttributes(_ raw: String) -> XMLNode {
        let source = raw as NSString
        let attributes = XMLNode()
        for match in attributePattern.matches(in: raw, range: NSRange(location: 0, length: source.length)) {
            let name = source.substring(with: match.range(at: 1))
            let quoted = match.range(at: 2).location != NSNotFound ? match.range(at: 2) : match.range(at: 3)
            attributes[name] = .text(decodeEntities(source.substring(with: quoted)))
        }
        return attributes
    }

    private static let namedEntities = ["lt": "<", "gt": ">", "amp": "&", "quot": "\"", "apos": "'"]

    /// XML predefined and numeric references; anything else (`&nbsp;`, a bare `&`) stays as written.
    private static func decodeEntities(_ text: String) -> String {
        let source = text as NSString
        var out = ""
        var cursor = 0
        for match in entityPattern.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            out += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            let raw = source.substring(with: match.range)
            let name = source.substring(with: match.range(at: 1))
            if let named = namedEntities[name] {
                out += named
            } else {
                let hex = name.hasPrefix("#x") || name.hasPrefix("#X")
                let code = hex ? Int(name.dropFirst(2), radix: 16) : Int(name.dropFirst())
                if let code, code <= 0x10FFFF, let scalar = Unicode.Scalar(code) {
                    out.unicodeScalars.append(scalar)
                } else {
                    out += raw
                }
            }
            cursor = match.range.location + match.range.length
        }
        out += source.substring(from: cursor)
        return out
    }
}
