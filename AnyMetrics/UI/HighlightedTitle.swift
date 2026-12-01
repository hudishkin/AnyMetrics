import SwiftUI

/// Fill applied only to the highlighted span of a wrapping title.
enum HighlightStyle {
    case color(Color)
    case gradient(Gradient, startPoint: UnitPoint = .leading, endPoint: UnitPoint = .trailing)
}

/// Multiline title with a single highlighted span filled by color or gradient.
struct HighlightedTitle: View {
    var prefix: String
    var highlight: String
    var suffix: String
    var font: Font
    var baseColor: Color
    var highlightStyle: HighlightStyle
    var alignment: TextAlignment

    init(
        prefix: String,
        highlight: String,
        suffix: String,
        font: Font,
        baseColor: Color,
        highlightStyle: HighlightStyle,
        alignment: TextAlignment = .leading
    ) {
        self.prefix = prefix
        self.highlight = highlight
        self.suffix = suffix
        self.font = font
        self.baseColor = baseColor
        self.highlightStyle = highlightStyle
        self.alignment = alignment
    }

    /// Splits `text` on the first occurrence of `highlight`. Falls back to plain text if missing or empty.
    init(
        text: String,
        highlight: String,
        font: Font,
        baseColor: Color,
        highlightStyle: HighlightStyle,
        alignment: TextAlignment = .leading
    ) {
        if !highlight.isEmpty, let range = text.range(of: highlight) {
            self.prefix = String(text[..<range.lowerBound])
            self.highlight = String(text[range])
            self.suffix = String(text[range.upperBound...])
        } else {
            self.prefix = ""
            self.highlight = ""
            self.suffix = text
        }
        self.font = font
        self.baseColor = baseColor
        self.highlightStyle = highlightStyle
        self.alignment = alignment
    }

    var body: some View {
        if highlight.isEmpty {
            Text(prefix + suffix)
                .font(font)
                .foregroundColor(baseColor)
                .multilineTextAlignment(alignment)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: frameAlignment)
        } else {
            let full = Text(prefix) + Text(highlight) + Text(suffix)
            let mask = Text(prefix).foregroundColor(.clear)
                + Text(highlight).foregroundColor(.white)
                + Text(suffix).foregroundColor(.clear)
            full
                .font(font)
                .foregroundColor(baseColor)
                .multilineTextAlignment(alignment)
                .fixedSize(horizontal: false, vertical: true)
                .overlay {
                    highlightFill
                        .mask(
                            mask
                                .font(font)
                                .multilineTextAlignment(alignment)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: frameAlignment)
                        )
                        .allowsHitTesting(false)
                }
                .frame(maxWidth: .infinity, alignment: frameAlignment)
        }
    }

    private var frameAlignment: Alignment {
        switch alignment {
        case .leading: return .leading
        case .trailing: return .trailing
        case .center: return .center
        @unknown default: return .leading
        }
    }

    @ViewBuilder
    private var highlightFill: some View {
        switch highlightStyle {
        case .color(let color):
            color
        case .gradient(let gradient, let startPoint, let endPoint):
            LinearGradient(gradient: gradient, startPoint: startPoint, endPoint: endPoint)
        }
    }
}
