import Foundation
import SwiftyJSON
import SwiftSoup

public enum ParseRulePathBuilder {

    public struct TapTarget: Equatable {
        public let range: NSRange
        public let parseRule: String

        public init(range: NSRange, parseRule: String) {
            self.range = range
            self.parseRule = parseRule
        }
    }

    public enum ContentType {
        case json
        case html
    }

    public static func tapTargets(in text: String, type: ContentType) -> [TapTarget] {
        switch type {
        case .json:
            return jsonTapTargets(in: text)
        case .html:
            return htmlTapTargets(in: text)
        }
    }

    public static func parseRule(at location: Int, in targets: [TapTarget]) -> String? {
        tapTarget(at: location, in: targets)?.parseRule
    }

    public static func tapTarget(at location: Int, in targets: [TapTarget]) -> TapTarget? {
        let matching = targets.filter { NSLocationInRange(location, $0.range) }
        return matching.min(by: { $0.range.length < $1.range.length })
    }

    // MARK: - JSON

    private static func jsonTapTargets(in text: String) -> [TapTarget] {
        guard !text.isEmpty,
              let data = text.data(using: .utf8),
              (try? JSON(data: data)) != nil else { return [] }

        var scanner = JSONTextScanner(text: text as NSString)
        scanner.scanValue(path: "")
        return scanner.targets.map { TapTarget(range: $0.range, parseRule: $0.path) }
    }

    // MARK: - HTML

    private static func htmlTapTargets(in html: String) -> [TapTarget] {
        guard !html.isEmpty,
              let document = try? SwiftSoup.parse(html),
              let elements = try? document.select("*") else { return [] }

        // Keep one source range per text node. Matching each node against the whole
        // string would also match attributes and produce n² targets for repeated rows.
        var ranges = textRanges(in: html)
        var idCounts = [String: Int]()
        for element in elements where !element.id().isEmpty {
            idCounts[element.id().lowercased(), default: 0] += 1
        }

        var targets: [TapTarget] = []
        var stack: [(node: Node, selector: String)] = [(document, "")]
        while let (node, parent) = stack.popLast() {
            if let text = node as? TextNode {
                let key = text.getWholeText().trimmingCharacters(in: .whitespacesAndNewlines)
                if !key.isEmpty, !parent.isEmpty, let range = ranges[key]?.popLast() {
                    targets.append(TapTarget(range: range, parseRule: parent))
                }
                continue
            }
            let children = node.getChildNodes()
            var index = children.reduce(0) { $0 + ($1 is Element ? 1 : 0) }
            for child in children.reversed() {
                guard let element = child as? Element else {
                    if child is TextNode { stack.append((child, parent)) }
                    continue
                }
                defer { index -= 1 }
                let id = element.id()
                let tag = element.tagName().lowercased()
                let selector: String
                if idCounts[id.lowercased()] == 1, id.range(of: #"^[a-zA-Z_][\w-]*$"#, options: .regularExpression) != nil {
                    selector = "#\(id)"
                } else if parent.isEmpty || tag == "head" || tag == "body" {
                    selector = tag
                } else {
                    selector = "\(parent) > \(tag):nth-child(\(index))"
                }
                stack.append((element, selector))
            }
        }
        return targets
    }

    private static func textRanges(in html: String) -> [String: [NSRange]] {
        let source = html as NSString
        let pattern = #"(?is)<!--.*?-->|<(script|style)\b[^>]*>.*?</\1\s*>|<(?:[^>"']|"[^"]*"|'[^']*')*>|([^<]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [:] }
        let visible = CharacterSet.whitespacesAndNewlines.inverted
        var ranges: [String: [NSRange]] = [:]
        let tokens = regex.matches(in: html, range: NSRange(location: 0, length: source.length))
        for token in tokens.reversed() {
            let raw = token.range(at: 2)
            guard raw.location != NSNotFound else { continue }
            let first = source.rangeOfCharacter(from: visible, range: raw)
            guard first.location != NSNotFound else { continue }
            let last = source.rangeOfCharacter(from: visible, options: .backwards, range: raw)
            let range = NSRange(location: first.location, length: NSMaxRange(last) - first.location)
            let text = source.substring(with: range)
            let decoded = text.contains("&") ? (try? Entities.unescape(text)) ?? text : text
            ranges[decoded.trimmingCharacters(in: .whitespacesAndNewlines), default: []].append(range)
        }
        return ranges
    }
}

// MARK: - JSON Scanner

private struct ScannedTarget {
    let range: NSRange
    let path: String
}

/// JSON string content may still contain `\"` escapes; PathBuilder scans raw text.
private func unescapeJSONKey(_ key: String) -> String {
    var result = ""
    var index = key.startIndex
    while index < key.endIndex {
        let character = key[index]
        if character == "\\", key.index(after: index) < key.endIndex {
            let next = key[key.index(after: index)]
            switch next {
            case "\"", "\\", "/":
                result.append(next)
            case "n":
                result.append("\n")
            case "t":
                result.append("\t")
            case "r":
                result.append("\r")
            case "b":
                result.append("\u{0008}")
            case "f":
                result.append("\u{000C}")
            default:
                result.append(next)
            }
            index = key.index(index, offsetBy: 2)
            continue
        }
        result.append(character)
        index = key.index(after: index)
    }
    return result
}

private enum JSONChar {
    static let openBrace = unichar(UInt8(ascii: "{"))
    static let closeBrace = unichar(UInt8(ascii: "}"))
    static let openBracket = unichar(UInt8(ascii: "["))
    static let closeBracket = unichar(UInt8(ascii: "]"))
    static let quote = unichar(UInt8(ascii: "\""))
    static let colon = unichar(UInt8(ascii: ":"))
    static let comma = unichar(UInt8(ascii: ","))
    static let backslash = unichar(UInt8(ascii: "\\"))
    static let minus = unichar(UInt8(ascii: "-"))
    static let dot = unichar(UInt8(ascii: "."))
    static let e = unichar(UInt8(ascii: "e"))
    static let upperE = unichar(UInt8(ascii: "E"))
    static let plus = unichar(UInt8(ascii: "+"))
    static let t = unichar(UInt8(ascii: "t"))
    static let f = unichar(UInt8(ascii: "f"))
    static let n = unichar(UInt8(ascii: "n"))
    static let zero = unichar(UInt8(ascii: "0"))
    static let nine = unichar(UInt8(ascii: "9"))
}

private struct JSONTextScanner {
    let text: NSString
    var index = 0
    var targets: [ScannedTarget] = []

    mutating func skipWhitespace() {
        while index < text.length {
            let character = text.character(at: index)
            if character == 32 || character == 9 || character == 10 || character == 13 {
                index += 1
            } else {
                break
            }
        }
    }

    mutating func scanValue(path: String) {
        skipWhitespace()
        guard index < text.length else { return }

        switch text.character(at: index) {
        case JSONChar.openBrace:
            scanObject(path: path)
        case JSONChar.openBracket:
            scanArray(path: path)
        case JSONChar.quote:
            let range = scanString()
            if !path.isEmpty {
                targets.append(ScannedTarget(range: range, path: path))
            }
        case JSONChar.t, JSONChar.f, JSONChar.n:
            let range = scanLiteral()
            if !path.isEmpty {
                targets.append(ScannedTarget(range: range, path: path))
            }
        default:
            if isDigit(text.character(at: index)) || text.character(at: index) == JSONChar.minus {
                let range = scanNumber()
                if !path.isEmpty {
                    targets.append(ScannedTarget(range: range, path: path))
                }
            }
        }
    }

    mutating func scanObject(path: String) {
        index += 1
        skipWhitespace()

        if index < text.length, text.character(at: index) == JSONChar.closeBrace {
            index += 1
            return
        }

        while index < text.length {
            skipWhitespace()
            let keyRange = scanString()
            let key = String(text.substring(with: keyRange).dropFirst().dropLast())
            skipWhitespace()

            if index < text.length, text.character(at: index) == JSONChar.colon {
                index += 1
            }

            let childPath = DocumentPath.append(path, segment: unescapeJSONKey(key))
            scanValue(path: childPath)
            skipWhitespace()

            if index < text.length, text.character(at: index) == JSONChar.comma {
                index += 1
                continue
            }

            if index < text.length, text.character(at: index) == JSONChar.closeBrace {
                index += 1
                break
            }
        }
    }

    mutating func scanArray(path: String) {
        index += 1
        skipWhitespace()

        if index < text.length, text.character(at: index) == JSONChar.closeBracket {
            index += 1
            return
        }

        var itemIndex = 0
        while index < text.length {
            let childPath = DocumentPath.appendIndex(path, index: itemIndex)
            scanValue(path: childPath)
            itemIndex += 1
            skipWhitespace()

            if index < text.length, text.character(at: index) == JSONChar.comma {
                index += 1
                continue
            }

            if index < text.length, text.character(at: index) == JSONChar.closeBracket {
                index += 1
                break
            }
        }
    }

    mutating func scanString() -> NSRange {
        let start = index
        index += 1

        while index < text.length {
            let character = text.character(at: index)
            if character == JSONChar.backslash {
                index = min(index + 2, text.length)
                continue
            }
            if character == JSONChar.quote {
                index += 1
                break
            }
            index += 1
        }

        return NSRange(location: start, length: index - start)
    }

    mutating func scanNumber() -> NSRange {
        let start = index

        if text.character(at: index) == JSONChar.minus {
            index += 1
        }

        while index < text.length {
            let character = text.character(at: index)
            if isDigit(character)
                || character == JSONChar.dot
                || character == JSONChar.e
                || character == JSONChar.upperE
                || character == JSONChar.plus
                || character == JSONChar.minus {
                index += 1
            } else {
                break
            }
        }

        return NSRange(location: start, length: index - start)
    }

    mutating func scanLiteral() -> NSRange {
        let start = index

        switch text.character(at: index) {
        case JSONChar.n:
            index += 4
        case JSONChar.t:
            index += 4
        case JSONChar.f:
            index += 5
        default:
            break
        }

        return NSRange(location: start, length: index - start)
    }

    private func isDigit(_ character: unichar) -> Bool {
        character >= JSONChar.zero && character <= JSONChar.nine
    }
}
