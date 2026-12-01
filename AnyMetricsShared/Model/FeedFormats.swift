import Foundation

/// Converts CSV / RSS / Atom / XML bodies into JSON-compatible structures so
/// DocumentPath parseRules and TransformPipeline can run unchanged.
///
/// Canonical projections (DocumentPath roots):
/// - CSV → `{ "rows": [ { <header>: <cell>, ... }, ... ] }`
/// - RSS / Atom → `{ "items": [ { title, link, publishedAt, id, summary }, ... ] }`
/// - XML → `{ "root": <elementTree> }` where attributes live under `@attributes`
///   and character data under `#text`; repeated sibling tags become arrays.
public enum FeedFormats {
    public enum Kind: String, Sendable {
        case csv, rss, atom, xml
    }

    /// Detect format from MIME or body sniffing.
    public static func detect(data: Data, contentType: String? = nil, url: URL? = nil) -> Kind? {
        let mime = (contentType ?? "").lowercased()
        let head = String(data: data.prefix(400), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if mime.contains("csv") || url?.pathExtension.lowercased() == "csv" { return .csv }
        if mime.contains("rss") || head.range(of: "<rss", options: .caseInsensitive) != nil { return .rss }
        if mime.contains("atom") || head.range(of: "<feed", options: .caseInsensitive) != nil { return .atom }
        if mime.contains("xml") || head.hasPrefix("<?xml") || head.hasPrefix("<") && !head.lowercased().hasPrefix("<!doctype html") {
            if head.range(of: "<rss", options: .caseInsensitive) != nil { return .rss }
            if head.range(of: "<feed", options: .caseInsensitive) != nil { return .atom }
            return .xml
        }
        if looksLikeCSV(head) { return .csv }
        return nil
    }

    /// Parse body into JSON `Data` (`{ "rows": [...] }` for CSV, `{ "items": [...] }` for feeds).
    public static func jsonData(from data: Data, kind: Kind) throws -> Data {
        let object = try jsonObject(from: data, kind: kind)
        return try JSONSerialization.data(withJSONObject: object, options: [])
    }

    public static func jsonObject(from data: Data, kind: Kind) throws -> [String: Any] {
        switch kind {
        case .csv:
            return ["rows": try parseCSV(data)]
        case .rss, .atom:
            return ["items": try parseFeedItems(data, kind: kind)]
        case .xml:
            return try parseGenericXML(data)
        }
    }

    // MARK: - CSV

    private static func parseCSV(_ data: Data) throws -> [[String: String]] {
        guard let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1) else {
            throw FeedFormatError.decodeFailed
        }
        let lines = text.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.isEmpty }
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
            let trimmed = header.trimmingCharacters(in: .whitespacesAndNewlines)
            let base = trimmed.isEmpty ? "column\(index)" : trimmed
            let count = seen[base, default: 0]
            seen[base] = count + 1
            return count == 0 ? base : "\(base)_\(count + 1)"
        }
    }

    private static func splitCSVLine(_ line: String) -> [String] {
        var cells: [String] = []
        var current = ""
        var inQuotes = false
        var index = line.startIndex
        while index < line.endIndex {
            let ch = line[index]
            if ch == "\"" {
                let next = line.index(after: index)
                if inQuotes, next < line.endIndex, line[next] == "\"" {
                    current.append("\"")
                    index = line.index(after: next)
                    continue
                }
                inQuotes.toggle()
                index = next
                continue
            }
            if ch == ",", !inQuotes {
                cells.append(current)
                current = ""
                index = line.index(after: index)
                continue
            }
            current.append(ch)
            index = line.index(after: index)
        }
        cells.append(current)
        return cells
    }

    private static func looksLikeCSV(_ head: String) -> Bool {
        let first = head.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return first.contains(",") && !first.contains("<")
    }

    // MARK: - Feeds / XML

    private static func parseFeedItems(_ data: Data, kind: Kind) throws -> [[String: String]] {
        let xml = try XMLDocumentWrapper(data: data)
        let path = kind == .rss ? "//item" : "//entry"
        return xml.elements(at: path).map { element in
            var row: [String: String] = [:]
            row["title"] = element.childText("title")
            row["link"] = element.childText("link") ?? element.attribute("href", ofChild: "link")
            row["publishedAt"] = element.childText("pubDate")
                ?? element.childText("published")
                ?? element.childText("updated")
                ?? ""
            row["id"] = element.childText("guid") ?? element.childText("id") ?? ""
            row["summary"] = element.childText("description") ?? element.childText("summary") ?? ""
            return row
        }
    }

    private static func parseGenericXML(_ data: Data) throws -> [String: Any] {
        let xml = try XMLDocumentWrapper(data: data)
        return ["root": xml.rootDictionary()]
    }
}

public enum FeedFormatError: Error {
    case decodeFailed
    case xmlFailed
}

// Minimal Foundation XML helper (no third-party dependency).
private final class XMLDocumentWrapper: NSObject, XMLParserDelegate {
    private var stack: [[String: Any]] = []
    private var textStack: [String] = []
    private var root: [String: Any] = [:]
    private var parseError: Error?

    init(data: Data) throws {
        super.init()
        let parser = XMLParser(data: data)
        parser.delegate = self
        stack = [[:]]
        textStack = [""]
        guard parser.parse(), parseError == nil else { throw FeedFormatError.xmlFailed }
        root = stack.first ?? [:]
    }

    func elements(at xpath: String) -> [XMLElementView] {
        // Supports //item and //entry only (feed use-case).
        let name: String
        if xpath.hasSuffix("item") { name = "item" }
        else if xpath.hasSuffix("entry") { name = "entry" }
        else { return [] }
        return collect(name: name, from: root).map(XMLElementView.init)
    }

    func rootDictionary() -> [String: Any] { root }

    private func collect(name: String, from node: [String: Any]) -> [[String: Any]] {
        var out: [[String: Any]] = []
        for (key, value) in node {
            if key == name {
                if let dict = value as? [String: Any] {
                    out.append(dict)
                } else if let list = value as? [[String: Any]] {
                    out.append(contentsOf: list)
                }
            }
            if let dict = value as? [String: Any] {
                out.append(contentsOf: collect(name: name, from: dict))
            } else if let list = value as? [[String: Any]] {
                for child in list {
                    out.append(contentsOf: collect(name: name, from: child))
                }
            }
        }
        return out
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        var node: [String: Any] = [:]
        if !attributeDict.isEmpty {
            node["@attributes"] = attributeDict
        }
        stack.append(node)
        textStack.append("")
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard !textStack.isEmpty else { return }
        textStack[textStack.count - 1] += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        guard var node = stack.popLast() else { return }
        let text = (textStack.popLast() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            if node.count <= 1, node["@attributes"] != nil || node.isEmpty {
                // Leaf with optional attributes.
                if node["@attributes"] == nil {
                    node = ["#text": text]
                } else {
                    node["#text"] = text
                }
            } else if node["#text"] == nil {
                node["#text"] = text
            }
        }
        guard !stack.isEmpty else {
            root = [elementName: simplify(node)]
            return
        }
        let value = simplify(node)
        var parent = stack.removeLast()
        if let existing = parent[elementName] {
            if var list = existing as? [Any] {
                list.append(value)
                parent[elementName] = list
            } else {
                parent[elementName] = [existing, value]
            }
        } else {
            parent[elementName] = value
        }
        stack.append(parent)
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        self.parseError = parseError
    }

    private func simplify(_ node: [String: Any]) -> Any {
        if node.count == 1, let text = node["#text"] {
            return text
        }
        if node.isEmpty { return "" }
        return node
    }
}

private struct XMLElementView {
    let node: [String: Any]

    init(_ node: [String: Any]) {
        self.node = node
    }

    func childText(_ name: String) -> String? {
        switch node[name] {
        case let s as String: return s
        case let dict as [String: Any]:
            if let text = dict["#text"] as? String { return text }
            return nil
        default: return nil
        }
    }

    func attribute(_ name: String, ofChild child: String) -> String? {
        guard let dict = node[child] as? [String: Any],
              let attrs = dict["@attributes"] as? [String: String] else { return nil }
        return attrs[name]
    }
}
