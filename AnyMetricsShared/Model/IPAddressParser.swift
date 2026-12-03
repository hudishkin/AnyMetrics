import Foundation
import Network

/// Detects and normalizes IPv4 / IPv6 addresses stored as metric content strings.
///
/// IPv4 requires a full dotted-quad so values like `"10"` or `"1.2"` stay numeric/text
/// (`Network.IPv4Address` accepts those as shorthand).
public enum IPAddressParser {
    public static func isIPAddress(_ raw: String) -> Bool {
        normalize(raw) != nil
    }

    /// Returns a canonical string form, or nil when `raw` is not an IP.
    public static func normalize(_ raw: String) -> String? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("["), trimmed.hasSuffix("]"), trimmed.count > 2 {
            trimmed = String(trimmed.dropFirst().dropLast())
        }
        if let slash = trimmed.firstIndex(of: "/") {
            trimmed = String(trimmed[..<slash])
        }
        if let zone = trimmed.firstIndex(of: "%") {
            trimmed = String(trimmed[..<zone])
        }

        if let v4 = parseIPv4(trimmed) {
            return v4
        }
        // IPv6 always contains `:`; Network handles compression and IPv4-mapped forms.
        if trimmed.contains(":"), let v6 = IPv6Address(trimmed) {
            return "\(v6)"
        }
        return nil
    }

    private static func parseIPv4(_ raw: String) -> String? {
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var octets: [String] = []
        octets.reserveCapacity(4)
        for part in parts {
            guard !part.isEmpty, part.count <= 3, part.allSatisfy(\.isNumber) else { return nil }
            if part.count > 1, part.hasPrefix("0") { return nil }
            guard let value = Int(part), (0...255).contains(value) else { return nil }
            octets.append(String(value))
        }
        return octets.joined(separator: ".")
    }
}
