import SwiftUI
import UIKit

public extension WidgetElementSpec {
    func resolvedFontDesign(for metric: Metric, palette: MetricWidgetPalette) -> WidgetFontDesign {
        if let fontDesign { return fontDesign }
        guard kind == .value else { return .system }
        if metric.type == .checkStatus || ((metric.rules?.type ?? .none) != .none) { return .rounded }
        return palette.widgetValue(for: metric).count >= 15 ? .system : .rounded
    }
}

private extension MetricWidgetPalette {
    func widgetValue(for metric: Metric) -> String {
        let value = MetricDisplayHelpers.valueString(
            for: metric,
            goodLabel: statusGoodLabel,
            badLabel: statusBadLabel,
            emptyLabel: emptyLabel,
            errorLabel: errorLabel
        )
        guard MetricDisplayHelpers.showsStaleValue(for: metric) else { return value }
        return "\(value) · \(MetricDisplayHelpers.staleMark())"
    }
}

public extension WidgetAdaptiveColor {
    func resolvedColor(for metric: Metric, fill: WidgetBackgroundFill, palette: MetricWidgetPalette) -> Color {
        // The default fill is always a dark gradient, in both color schemes.
        let onStatusGradient = fill == .statusGradient

        switch self {
        case .primary:
            return Color.primary
        case .secondary:
            return Color.secondary
        case .palettePrimary:
            if onStatusGradient { return Color.white.opacity(0.85) }
            return palette.textColor
        case .paletteSecondary:
            if onStatusGradient { return Color.white.opacity(0.65) }
            return palette.secondaryText
        case .onPastelSecondary:
            if onStatusGradient { return Color.white.opacity(0.65) }
            return Color(white: 0.32)
        case .value:
            // Good / Bad is carried by the fill itself.
            if onStatusGradient { return .white }
            if metric.type == .checkStatus || ((metric.rules?.type ?? .none) != .none) {
                if metric.updated == nil { return metric.refreshFailed ? palette.textErrorColor : palette.textColor }
                return metric.resultWithError ? palette.textErrorColor : palette.textSuccessColor
            }
            if fill == .system { return Color.primary }
            return palette.textColor
        }
    }
}

public struct WidgetAppearanceRenderer: View {
    public let metric: Metric
    public let appearance: WidgetSizeAppearance
    public let palette: MetricWidgetPalette
    public let sizeKey: WidgetSizeKey
    public let useGlassEffect: Bool
    /// When true, use Home Screen widget metrics (fonts, radius, surface) even inside the app.
    public let matchWidgetMetrics: Bool
    public let updatedAt: Date?
    public let isEditing: Bool
    public let selectedKind: WidgetElementKind?
    public var onSelect: ((WidgetElementKind) -> Void)?
    public var onDrag: ((WidgetElementKind, CGSize, CGSize) -> Void)?
    public var onDragEnd: ((WidgetElementKind) -> Void)?
    /// Pan background image (result-as-background or image fill). `translation` in points.
    public var onBackgroundDrag: ((CGSize, CGSize) -> Void)?
    public var onBackgroundDragEnd: (() -> Void)?
    public var onFittedSizes: (([WidgetElementKind: CGSize], CGSize) -> Void)?
    /// Historical image request URL. When set, the result image is loaded from it.
    public let resultImageURL: URL?

    @Environment(\.colorScheme) private var colorScheme
    @State private var fittedSizes: [WidgetElementKind: CGSize] = [:]

    public init(
        metric: Metric,
        appearance: WidgetSizeAppearance,
        palette: MetricWidgetPalette,
        sizeKey: WidgetSizeKey,
        useGlassEffect: Bool = false,
        matchWidgetMetrics: Bool = false,
        updatedAt: Date? = nil,
        isEditing: Bool = false,
        selectedKind: WidgetElementKind? = nil,
        onSelect: ((WidgetElementKind) -> Void)? = nil,
        onDrag: ((WidgetElementKind, CGSize, CGSize) -> Void)? = nil,
        onDragEnd: ((WidgetElementKind) -> Void)? = nil,
        onBackgroundDrag: ((CGSize, CGSize) -> Void)? = nil,
        onBackgroundDragEnd: (() -> Void)? = nil,
        onFittedSizes: (([WidgetElementKind: CGSize], CGSize) -> Void)? = nil,
        resultImageURL: URL? = nil
    ) {
        self.metric = metric
        self.appearance = appearance
        self.palette = palette
        self.sizeKey = sizeKey
        self.useGlassEffect = useGlassEffect
        self.matchWidgetMetrics = matchWidgetMetrics
        self.updatedAt = updatedAt ?? metric.updated
        self.isEditing = isEditing
        self.selectedKind = selectedKind
        self.onSelect = onSelect
        self.onDrag = onDrag
        self.onDragEnd = onDragEnd
        self.onBackgroundDrag = onBackgroundDrag
        self.onBackgroundDragEnd = onBackgroundDragEnd
        self.onFittedSizes = onFittedSizes
        self.resultImageURL = resultImageURL
    }

    private var usesWidgetChrome: Bool {
        matchWidgetMetrics || Bundle.isInWidget()
    }

    /// Result image as full-bleed background when the appearance flag is on.
    /// Otherwise `fill` is used (photo / URL / solid / gradient), and the result stays in the value slot.
    private var resultBackgroundImage: UIImage? {
        guard appearance.background.usesResultImageAsBackground,
              metric.resultKind == .image,
              let path = metric.resultImagePath
        else { return nil }
        return MetricResultImageStore.shared.loadImage(relativePath: path)
    }

    private var showsRemoteResultAsBackground: Bool {
        resultImageURL != nil
            && metric.resultKind == .image
            && appearance.background.usesResultImageAsBackground
    }

    private var usesResultImageAsBackground: Bool {
        showsRemoteResultAsBackground || resultBackgroundImage != nil
    }

    private var allowsBackgroundPan: Bool {
        if usesResultImageAsBackground { return true }
        if case .image = appearance.background.fill { return true }
        return false
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                backgroundLayer(size: geo.size)

                ForEach(orderedElements) { element in
                    if shouldShow(element) {
                        elementView(element, canvas: geo.size)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .onPreferenceChange(ElementFittedSizeKey.self) { sizes in
                fittedSizes = sizes
                onFittedSizes?(sizes, geo.size)
            }
            .modifier(CanvasEditGestureModifier(
                isEditing: isEditing,
                elements: appearance.elements.filter(shouldShow),
                canvas: geo.size,
                fittedSizes: fittedSizes,
                selectedKind: selectedKind,
                allowsBackgroundPan: allowsBackgroundPan,
                panImageContentKinds: resultImagePanKinds,
                onSelect: { onSelect?($0) },
                onDrag: { kind, translation in
                    onDrag?(kind, translation, geo.size)
                },
                onDragEnd: { onDragEnd?($0) },
                onBackgroundDrag: { translation in
                    onBackgroundDrag?(translation, geo.size)
                },
                onBackgroundDragEnd: { onBackgroundDragEnd?() }
            ))
        }
        .modifier(AppearanceSurfaceModifier(
            shape: appearance.background.shape,
            useWidgetSurface: Bundle.isInWidget(),
            clearContainerBackground: needsClearWidgetBackground
        ))
    }

    /// Circle / glass / translucent solid need a clear container so Home Screen wallpaper shows through.
    private var needsClearWidgetBackground: Bool {
        guard Bundle.isInWidget() else { return false }
        if appearance.background.shape == .circle { return true }
        if appearance.background.usesGlassEffect { return true }
        if case .solid(let color) = appearance.background.fill {
            return colorSpecHasAlpha(color)
        }
        return false
    }

    private func colorSpecHasAlpha(_ spec: WidgetColorSpec) -> Bool {
        switch spec {
        case .hex(let hex):
            var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleaned.hasPrefix("#") { cleaned.removeFirst() }
            guard cleaned.count == 8, let value = UInt64(cleaned, radix: 16) else { return false }
            return ((value & 0xFF000000) >> 24) < 255
        case .adaptiveHex(let light, let dark):
            return colorSpecHasAlpha(.hex(light)) || colorSpecHasAlpha(.hex(dark))
        case .adaptive:
            return false
        }
    }

    /// Value slot with a result image: drag pans image content instead of moving the frame.
    private var resultImagePanKinds: Set<WidgetElementKind> {
        guard metric.resultKind == .image,
              !usesResultImageAsBackground,
              let path = metric.resultImagePath,
              MetricResultImageStore.shared.loadImage(relativePath: path) != nil
        else { return [] }
        return [.value]
    }

    /// Selected element on top so it receives taps/drags over overlaps.
    private var orderedElements: [WidgetElementSpec] {
        appearance.elements.sorted { lhs, rhs in
            let lSelected = lhs.kind == selectedKind
            let rSelected = rhs.kind == selectedKind
            if lSelected != rSelected { return !lSelected && rSelected }
            return false
        }
    }

    private func shouldShow(_ element: WidgetElementSpec) -> Bool {
        guard element.isVisible || isEditing else { return false }
        switch element.kind {
        case .title:
            return isEditing || !metric.title.isEmpty
        case .value:
            // Result image is drawn as the background instead of the value slot.
            if usesResultImageAsBackground { return false }
            return true
        case .measure:
            return isEditing || !metric.measure.isEmpty
        case .updated:
            return isEditing || MetricDisplayHelpers.relativeUpdatedString(for: updatedAt) != nil
        }
    }

    @ViewBuilder
    private func elementView(_ element: WidgetElementSpec, canvas: CGSize) -> some View {
        let rect = pixelRect(for: element.frame, in: canvas)
        let text = text(for: element.kind)
        let color = resolveColor(element.color, for: element.kind)
            .opacity(element.isVisible ? 1 : (isEditing ? 0.35 : 0))
        let isSelected = selectedKind == element.kind
        let editPad: CGFloat = isEditing ? 4 : 0
        let showsResultImage = element.kind == .value
            && metric.resultKind == .image
            && !usesResultImageAsBackground
        let slotW = max(rect.width - editPad * 2, 8)
        let slotH = max(rect.height - editPad * 2, 8)

        // Slot keeps layout position/alignment; label hugs content so it can be grabbed.
        Color.clear
            .frame(width: rect.width, height: rect.height)
            .overlay(alignment: frameAlignment(element.alignment)) {
                Group {
                    if let url = resultImageURL,
                       element.kind == .value,
                       metric.resultKind == .image,
                       !usesResultImageAsBackground {
                        remoteResultImage(
                            url,
                            slotWidth: slotW,
                            slotHeight: slotH,
                            scale: element.resolvedImageScale,
                            offsetX: element.imageOffsetX,
                            offsetY: element.imageOffsetY
                        )
                    } else if showsResultImage, let path = metric.resultImagePath {
                        if let uiImage = MetricResultImageStore.shared.loadImage(relativePath: path) {
                            resultImageView(
                                uiImage,
                                slotWidth: slotW,
                                slotHeight: slotH,
                                scale: element.resolvedImageScale,
                                offsetX: element.imageOffsetX,
                                offsetY: element.imageOffsetY
                            )
                        } else {
                            imageLoadingPlaceholder
                                .frame(width: slotW, height: slotH)
                        }
                    } else {
                        Text(text)
                            .font(font(for: element, text: text))
                            .foregroundColor(color)
                            .lineLimit(lineLimit(for: element.kind))
                            .minimumScaleFactor(minimumScaleFactor(for: element.kind, text: text))
                            .multilineTextAlignment(textAlignment(element.alignment))
                            // Hug content, but never wider than the layout slot.
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(editPad)
                .background {
                    if isEditing {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(
                                isSelected ? Color.accentColor : Color.primary.opacity(0.25),
                                lineWidth: isSelected ? 2 : 1
                            )
                    }
                }
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: ElementFittedSizeKey.self,
                            value: [element.kind: proxy.size]
                        )
                    }
                )
            }
            .offset(x: rect.minX, y: rect.minY)
            .zIndex(isSelected ? 10 : zIndex(for: element.kind))
            .allowsHitTesting(false)
    }

    private func resultImageView(
        _ uiImage: UIImage,
        slotWidth: CGFloat,
        slotHeight: CGFloat,
        scale: Double,
        offsetX: Double,
        offsetY: Double
    ) -> some View {
        let s = CGFloat(scale)
        let ox = CGFloat(offsetX) * slotWidth * 0.5
        let oy = CGFloat(offsetY) * slotHeight * 0.5
        return Image(uiImage: uiImage)
            .resizable()
            .scaledToFill()
            .scaleEffect(s)
            .offset(x: ox, y: oy)
            .frame(width: slotWidth, height: slotHeight)
            .clipped()
    }

    private func remoteResultImage(
        _ url: URL,
        slotWidth: CGFloat,
        slotHeight: CGFloat,
        scale: Double,
        offsetX: Double,
        offsetY: Double
    ) -> some View {
        let s = CGFloat(scale)
        let ox = CGFloat(offsetX) * slotWidth * 0.5
        let oy = CGFloat(offsetY) * slotHeight * 0.5
        return AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            default:
                imageLoadingPlaceholder
            }
        }
        .scaleEffect(s)
        .offset(x: ox, y: oy)
        .frame(width: slotWidth, height: slotHeight)
        .clipped()
    }

    /// Visible fill while a remote result image is still loading (or failed).
    private var imageLoadingPlaceholder: Color {
        Color(uiColor: .secondarySystemFill)
    }

    private func zIndex(for kind: WidgetElementKind) -> Double {
        switch kind {
        case .title: return 1
        case .value: return 2
        case .measure: return 3
        case .updated: return 4
        }
    }

    private func text(for kind: WidgetElementKind) -> String {
        switch kind {
        case .title:
            return metric.title.isEmpty ? "—" : metric.title
        case .value:
            return palette.widgetValue(for: metric)
        case .measure:
            return metric.measure.isEmpty ? "—" : metric.measure
        case .updated:
            let time = MetricDisplayHelpers.relativeUpdatedString(for: updatedAt) ?? "—"
            guard showsStaleUpdate, updatedAt != nil else { return time }
            return "\(MetricDisplayHelpers.staleMark()) · \(time)"
        }
    }

    private func font(for element: WidgetElementSpec, text: String) -> Font {
        let scale = CGFloat(element.resolvedFontScale)
        let design = systemDesign(element.resolvedFontDesign(for: metric, palette: palette))
        switch element.kind {
        case .title:
            let base: CGFloat = sizeKey == .medium ? 14 : 13
            return .system(size: base * scale, weight: .semibold, design: design)
        case .measure:
            return .system(size: 13 * scale, weight: .medium, design: design)
        case .updated:
            return .system(size: 11 * scale, weight: .medium, design: design)
        case .value:
            return valueFont(for: text, scale: scale, design: design)
        }
    }

    private func systemDesign(_ design: WidgetFontDesign) -> Font.Design {
        switch design {
        case .system: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        case .monospaced: return .monospaced
        }
    }

    private func valueFont(for text: String, scale: CGFloat, design: Font.Design) -> Font {
        let base: CGFloat
        if sizeKey == .medium {
            switch text.count {
            case ..<4: base = 52
            case ..<6: base = 44
            case ..<10: base = 36
            case ..<15: base = 30
            default: base = 18
            }
        } else {
            switch text.count {
            case ..<4: base = 46
            case ..<6: base = 40
            case ..<10: base = 30
            case ..<15: base = 22
            default: base = 12
            }
        }
        let size = base * scale
        return .system(size: size, weight: size < 22 ? .medium : .bold, design: design)
            .monospacedDigit()
    }

    private func lineLimit(for kind: WidgetElementKind) -> Int {
        switch kind {
        case .title: return 2
        case .measure: return 1
        case .value:
            if isStatusMetric { return 1 }
            // Quotes need four lines on both the square and the wide widget.
            return 4
        case .updated: return 1
        }
    }

    private func minimumScaleFactor(for kind: WidgetElementKind, text: String) -> CGFloat {
        // Don't crush a quote down to an unreadable size just to avoid the ellipsis.
        if kind == .value, !isStatusMetric, text.count >= 15 { return 0.9 }
        return 0.5
    }

    private var isStatusMetric: Bool {
        metric.type == .checkStatus || ((metric.rules?.type ?? .none) != .none)
    }

    private var showsValueError: Bool {
        // Empty content with failed refresh (not a status Bad).
        metric.refreshFailed && metric.result.isEmpty && metric.resultKind != .image && !isStatusMetric
    }

    private var showsStaleUpdate: Bool {
        MetricDisplayHelpers.showsStaleUpdate(for: metric)
    }

    /// Light coral on the dark default fill; the asset red on photos and designed gradients.
    private var valueFailureColor: Color {
        if appearance.background.fill == .statusGradient {
            return Color(red: 1, green: 0.71, blue: 0.71)
        }
        return palette.textErrorColor
    }

    private func resolveColor(_ spec: WidgetColorSpec, for kind: WidgetElementKind) -> Color {
        if kind == .updated && showsStaleUpdate {
            return valueFailureColor
        }
        // Designed gradients store a hex, so they never reach the adaptive value token.
        // Status keeps Good/Bad; only a stale number or an empty error is recolored.
        if kind == .value, !isStatusMetric,
           showsValueError || MetricDisplayHelpers.showsStaleValue(for: metric) {
            return valueFailureColor
        }
        switch spec {
        case .hex(let hex):
            return Color(hex: hex) ?? palette.textColor
        case .adaptiveHex(let light, let dark):
            let hex = colorScheme == .dark ? dark : light
            return Color(hex: hex) ?? palette.textColor
        case .adaptive(let token):
            return token.resolvedColor(for: metric, fill: appearance.background.fill, palette: palette)
        }
    }

    private func pixelRect(for frame: NormalizedRect, in canvas: CGSize) -> CGRect {
        CGRect(
            x: frame.x * canvas.width,
            y: frame.y * canvas.height,
            width: frame.width * canvas.width,
            height: frame.height * canvas.height
        )
    }

    private func textAlignment(_ alignment: WidgetTextAlignment) -> TextAlignment {
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private func frameAlignment(_ alignment: WidgetTextAlignment) -> Alignment {
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    @ViewBuilder
    private func backgroundLayer(size: CGSize) -> some View {
        let shape = appearance.background.shape
        let fill = fillView
        let clipped: AnyView = {
            switch shape {
            case .circle:
                return AnyView(fill.clipShape(Circle()))
            case .roundedRect:
                return AnyView(fill.clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)))
            case .rectangle:
                return AnyView(fill)
            }
        }()

        clipped
            .frame(width: size.width, height: size.height)
            .overlay {
                if effectiveGlass, shape == .circle {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .opacity(0.45)
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [.white.opacity(0.7), .white.opacity(0.15)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 1.5
                                )
                        )
                }
            }
    }

    private var effectiveGlass: Bool {
        // Glass needs a clear container (see needsClearWidgetBackground).
        useGlassEffect && appearance.background.usesGlassEffect
    }

    private var cornerRadius: CGFloat {
        if usesWidgetChrome {
            if #available(iOS 26.0, *) { return 20 }
            return 16
        }
        if #available(iOS 26.0, *) { return 36 }
        return 24
    }

    @ViewBuilder
    private var fillView: some View {
        if showsRemoteResultAsBackground, let url = resultImageURL {
            remoteBackground(url)
        } else if let uiImage = resultBackgroundImage {
            transformedBackgroundImage(uiImage)
        } else {
            switch appearance.background.fill {
            case .system:
                if Bundle.isInWidget() {
                    Color("WidgetBackground")
                } else {
                    Color(uiColor: .secondarySystemGroupedBackground)
                }
            case .solid(let color):
                resolveColor(color, for: .title)
            case .gradient(let spec):
                gradientFill(
                    colors: spec.colors.map { resolveColor($0, for: .title) },
                    start: UnitPoint(x: spec.startX, y: spec.startY),
                    end: UnitPoint(x: spec.endX, y: spec.endY),
                    mesh: spec.mesh
                )
            case .statusGradient:
                gradientFill(
                    colors: statusPalette.colors,
                    start: statusPalette.start,
                    end: statusPalette.end,
                    mesh: statusPalette.mesh
                )
            case .image(let ref):
                imageFill(ref)
            }
        }
    }

    private func gradientFill(
        colors: [Color],
        start: UnitPoint,
        end: UnitPoint,
        mesh: WidgetMeshVariant? = nil
    ) -> some View {
        WidgetGradientFill(colors: colors, start: start, end: end, mesh: mesh)
    }

    private var statusPalette: WidgetStatusGradients.Palette {
        WidgetStatusGradients.palette(for: metric)
    }

    @ViewBuilder
    private func imageFill(_ ref: WidgetImageRef) -> some View {
        if let uiImage = loadImage(ref) {
            transformedBackgroundImage(uiImage)
        } else {
            Color(uiColor: .secondarySystemFill)
        }
    }

    private func remoteBackground(_ url: URL) -> some View {
        let mode: ContentMode = appearance.background.imageContentMode == .fit ? .fit : .fill
        let scale = CGFloat(appearance.background.resolvedImageScale)
        let ox = CGFloat(appearance.background.imageOffsetX)
        let oy = CGFloat(appearance.background.imageOffsetY)
        return GeometryReader { geo in
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().aspectRatio(contentMode: mode)
                default:
                    imageLoadingPlaceholder
                }
            }
            .scaleEffect(scale)
            .offset(x: ox * geo.size.width * 0.5, y: oy * geo.size.height * 0.5)
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
    }

    private func transformedBackgroundImage(_ uiImage: UIImage) -> some View {
        let mode: ContentMode = appearance.background.imageContentMode == .fit ? .fit : .fill
        let scale = CGFloat(appearance.background.resolvedImageScale)
        let ox = CGFloat(appearance.background.imageOffsetX)
        let oy = CGFloat(appearance.background.imageOffsetY)
        return GeometryReader { geo in
            Image(uiImage: uiImage)
                .resizable()
                .aspectRatio(contentMode: mode)
                .scaleEffect(scale)
                .offset(x: ox * geo.size.width * 0.5, y: oy * geo.size.height * 0.5)
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
        }
    }

    private func loadImage(_ ref: WidgetImageRef) -> UIImage? {
        switch ref {
        case .file(let path):
            return WidgetBackgroundStore.shared.loadImage(relativePath: path)
        case .base64(let string):
            guard let data = Data(base64Encoded: string, options: .ignoreUnknownCharacters) else { return nil }
            return UIImage(data: data)
        case .url:
            // URL backgrounds should be cached to file before render; show placeholder otherwise.
            return nil
        }
    }
}

private struct ElementFittedSizeKey: PreferenceKey {
    static var defaultValue: [WidgetElementKind: CGSize] = [:]

    static func reduce(value: inout [WidgetElementKind: CGSize], nextValue: () -> [WidgetElementKind: CGSize]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Single canvas gesture with manual hit-testing so overlaps don't steal drags.
private struct CanvasEditGestureModifier: ViewModifier {
    let isEditing: Bool
    let elements: [WidgetElementSpec]
    let canvas: CGSize
    let fittedSizes: [WidgetElementKind: CGSize]
    let selectedKind: WidgetElementKind?
    let allowsBackgroundPan: Bool
    /// Element kinds whose drag pans image content (handled by parent via onDrag).
    let panImageContentKinds: Set<WidgetElementKind>
    let onSelect: (WidgetElementKind) -> Void
    let onDrag: (WidgetElementKind, CGSize) -> Void
    let onDragEnd: (WidgetElementKind) -> Void
    let onBackgroundDrag: (CGSize) -> Void
    let onBackgroundDragEnd: () -> Void

    @State private var activeKind: WidgetElementKind?
    @State private var draggingBackground = false
    @State private var hasMoved = false

    func body(content: Content) -> some View {
        if isEditing {
            content.gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if activeKind == nil && !draggingBackground {
                            if let kind = hitTest(at: value.startLocation) {
                                activeKind = kind
                                onSelect(kind)
                            } else if allowsBackgroundPan {
                                draggingBackground = true
                            } else if let selectedKind {
                                activeKind = selectedKind
                                onSelect(selectedKind)
                            }
                        }
                        let delta = value.translation
                        guard hasMoved || hypot(delta.width, delta.height) >= 3 else { return }
                        hasMoved = true
                        if draggingBackground {
                            onBackgroundDrag(value.translation)
                        } else if let activeKind {
                            onDrag(activeKind, value.translation)
                        }
                    }
                    .onEnded { _ in
                        defer {
                            activeKind = nil
                            draggingBackground = false
                            hasMoved = false
                        }
                        guard hasMoved else { return }
                        if draggingBackground {
                            onBackgroundDragEnd()
                        } else if let activeKind {
                            onDragEnd(activeKind)
                        }
                    }
            )
        } else {
            content
        }
    }

    /// Prefer selected if under finger; otherwise the smallest content box that contains the point.
    private func hitTest(at point: CGPoint) -> WidgetElementKind? {
        let hits: [(WidgetElementKind, CGFloat)] = elements.compactMap { element in
            let rect = contentRect(for: element).insetBy(dx: -6, dy: -6)
            guard rect.contains(point) else { return nil }
            return (element.kind, rect.width * rect.height)
        }
        if let selectedKind,
           hits.contains(where: { $0.0 == selectedKind }) {
            return selectedKind
        }
        return hits.min(by: { $0.1 < $1.1 })?.0
    }

    private func contentRect(for element: WidgetElementSpec) -> CGRect {
        let slot = CGRect(
            x: element.frame.x * canvas.width,
            y: element.frame.y * canvas.height,
            width: element.frame.width * canvas.width,
            height: element.frame.height * canvas.height
        )
        // Image slots use the full layout frame for hit-testing (content is clipped inside).
        if panImageContentKinds.contains(element.kind) {
            return slot
        }
        guard let fitted = fittedSizes[element.kind] else { return slot }

        let x: CGFloat
        switch element.alignment {
        case .leading: x = slot.minX
        case .center: x = slot.midX - fitted.width / 2
        case .trailing: x = slot.maxX - fitted.width
        }
        let y = slot.midY - fitted.height / 2
        return CGRect(x: x, y: y, width: fitted.width, height: fitted.height)
    }
}

// MARK: - Status gradients

/// Default fill: status metrics get good/bad, everything else a dark mesh picked by metric id.
/// Every palette is dark enough for white type in both color schemes.
enum WidgetStatusGradients {
    struct Palette {
        var colors: [Color]
        var start: UnitPoint = .topTrailing
        var end: UnitPoint = .bottomLeading
        var mesh: WidgetMeshVariant?
    }

    static func palette(for metric: Metric) -> Palette {
        let hasStatus = metric.type == .checkStatus || ((metric.rules?.type ?? .none) != .none)
        // Empty + failed refresh (not status Bad); stale refresh keeps previous gradient.
        let showsError = metric.refreshFailed && metric.result.isEmpty
            && metric.resultKind != .image && !hasStatus

        if hasStatus {
            if metric.updated == nil { return autoPalettes[automaticPaletteIndex(for: metric)] }
            return metric.resultWithError ? bad : good
        }
        if showsError { return bad }
        return autoPalettes[automaticPaletteIndex(for: metric)]
    }

    /// Same id keeps the same background across launches (FNV-1a over the UUID bytes).
    static func automaticPaletteIndex(for metric: Metric) -> Int {
        if let index = metric.widgetAppearance?.automaticPaletteIndex, autoPalettes.indices.contains(index) {
            return index
        }
        let uuid = metric.id.uuid
        let bytes: [UInt8] = [
            uuid.0, uuid.1, uuid.2, uuid.3, uuid.4, uuid.5, uuid.6, uuid.7,
            uuid.8, uuid.9, uuid.10, uuid.11, uuid.12, uuid.13, uuid.14, uuid.15
        ]
        let hash = bytes.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
        return Int(hash % UInt32(autoPalettes.count))
    }

    /// Gallery gradients whose corners stay dark under the leading title and the bottom row.
    private static let autoPalettes: [Palette] = [
        Palette(colors: colors(0x4C1D95, 0xD946EF, 0x2563EB), mesh: .gleam),
        Palette(colors: colors(0x0B1026, 0x4C1D95, 0xDB2777), mesh: .bloom),
        Palette(colors: colors(0x0C0A09, 0x7C2D12, 0xEA580C), mesh: .orbit),
        Palette(colors: colors(0x312E81, 0x7C3AED, 0xE11D48), mesh: .bloom),
        Palette(colors: colors(0x4C0519, 0xBE123C, 0xC2410C), mesh: .bloom),
        Palette(colors: colors(0x0F172A, 0x1D4ED8, 0x0F766E), mesh: .orbit),
        Palette(colors: colors(0x0E7490, 0x6D28D9, 0xDB2777), mesh: .bloom)
    ]

    private static let good = Palette(colors: colors(0x022C22, 0x065F46, 0x059669), mesh: .bloom)
    private static let bad = Palette(colors: colors(0x4C0519, 0x9F1239, 0xE11D48), mesh: .bloom)

    private static func colors(_ hexes: UInt32...) -> [Color] {
        hexes.map { hex in
            Color(
                .sRGB,
                red: Double((hex >> 16) & 0xFF) / 255,
                green: Double((hex >> 8) & 0xFF) / 255,
                blue: Double(hex & 0xFF) / 255
            )
        }
    }
}

/// Mesh on iOS 18. Earlier systems keep the linear ramp.
public struct WidgetGradientFill: View {
    public let colors: [Color]
    public var start: UnitPoint
    public var end: UnitPoint
    public var mesh: WidgetMeshVariant?
    /// Pulls the same gradient toward white. Used by the share card, not the widget.
    public var lightened: Bool

    public init(
        colors: [Color],
        start: UnitPoint = .topTrailing,
        end: UnitPoint = .bottomLeading,
        mesh: WidgetMeshVariant? = nil,
        lightened: Bool = false
    ) {
        self.colors = colors
        self.start = start
        self.end = end
        self.mesh = mesh
        self.lightened = lightened
    }

    public var body: some View {
        let display = lightened ? colors.map(ShareGradientLighten.color) : colors
        if #available(iOS 18.0, *) {
            if let mesh, mesh.isDesigned {
                DesignedMeshFill(variant: mesh, lightened: lightened)
            } else {
                WidgetMeshFill(colors: display, mesh: mesh)
            }
        } else {
            LinearGradient(colors: display, startPoint: start, endPoint: end)
        }
    }
}

/// Share-card field: the widget gradient, light enough for dark caption text.
public struct WidgetShareBackdrop: View {
    public let metric: Metric

    public init(metric: Metric) {
        self.metric = metric
    }

    public var body: some View {
        switch metric.resolvedAppearance.small.background.fill {
        case .statusGradient:
            let palette = WidgetStatusGradients.palette(for: metric)
            WidgetGradientFill(
                colors: palette.colors,
                start: palette.start,
                end: palette.end,
                mesh: palette.mesh,
                lightened: true
            )
        case .gradient(let spec):
            WidgetGradientFill(
                colors: spec.colors.map { color(from: $0) },
                start: UnitPoint(x: spec.startX, y: spec.startY),
                end: UnitPoint(x: spec.endX, y: spec.endY),
                mesh: spec.mesh,
                lightened: true
            )
        case .solid(let spec):
            ShareGradientLighten.color(color(from: spec))
        case .system, .image:
            let palette = WidgetStatusGradients.palette(for: metric)
            LinearGradient(
                colors: palette.colors.map(ShareGradientLighten.color),
                startPoint: palette.start,
                endPoint: palette.end
            )
        }
    }

    private func color(from spec: WidgetColorSpec) -> Color {
        switch spec {
        case .hex(let hex):
            return Color(hex: hex) ?? Self.fallback
        case .adaptiveHex(let light, _):
            return Color(hex: light) ?? Self.fallback
        case .adaptive:
            return Self.fallback
        }
    }

    private static let fallback = Color(red: 0.96, green: 0.93, blue: 0.88)
}

enum ShareGradientLighten {
    /// Keeps the hue, but raises dark stops so the card stays light.
    static func color(_ color: Color) -> Color {
        let resolved = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return color }

        let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        let floor: CGFloat = 0.8
        var mix: CGFloat = 0.22
        if luminance < floor {
            mix = max(mix, (floor - luminance) / max(1 - luminance, 0.01))
        }
        mix = min(mix, 0.84)
        return Color(
            .sRGB,
            red: Double(red + (1 - red) * mix),
            green: Double(green + (1 - green) * mix),
            blue: Double(blue + (1 - blue) * mix)
        )
    }
}

/// Static mesh. Home Screen widgets snapshot this once.
@available(iOS 18.0, *)
private struct WidgetMeshFill: View {
    let colors: [Color]
    var mesh: WidgetMeshVariant?

    var body: some View {
        MeshGradient(
            width: 3,
            height: 3,
            points: Self.points(for: mesh),
            colors: Self.vertices(from: colors, mesh: mesh)
        )
    }

    private static func points(for mesh: WidgetMeshVariant?) -> [SIMD2<Float>] {
        switch mesh {
        case .cosmos:
            return [
                SIMD2(0, 0), SIMD2(0.5, 0), SIMD2(1, 0),
                SIMD2(0, 0.5), SIMD2(0.82, 0.18), SIMD2(1, 0.4),
                SIMD2(0, 1), SIMD2(0.5, 1), SIMD2(1, 1)
            ]
        case .bloom:
            return [
                SIMD2(0, 0), SIMD2(0.5, 0), SIMD2(1, 0),
                SIMD2(0, 0.62), SIMD2(0.2, 0.8), SIMD2(1, 0.5),
                SIMD2(0, 1), SIMD2(0.42, 1), SIMD2(1, 1)
            ]
        case .ribbon:
            return [
                SIMD2(0, 0), SIMD2(0.5, 0), SIMD2(1, 0),
                SIMD2(0, 0.55), SIMD2(0.48, 0.74), SIMD2(1, 0.62),
                SIMD2(0, 1), SIMD2(0.28, 1), SIMD2(1, 1)
            ]
        case .orbit:
            return [
                SIMD2(0, 0), SIMD2(0.5, 0), SIMD2(1, 0),
                SIMD2(0, 0.5), SIMD2(0.4, 0.44), SIMD2(1, 0.5),
                SIMD2(0, 1), SIMD2(0.5, 1), SIMD2(1, 1)
            ]
        case nil, .haze, .wave, .tide, .gleam, .blush, .citrus, .glow, .beam, .silk, .iris:
            return [
                SIMD2(0, 0), SIMD2(0.5, 0), SIMD2(1, 0),
                SIMD2(0, 0.5), SIMD2(0.32, 0.36), SIMD2(1, 0.5),
                SIMD2(0, 1), SIMD2(0.5, 1), SIMD2(1, 1)
            ]
        }
    }

    private static func vertices(from colors: [Color], mesh: WidgetMeshVariant?) -> [Color] {
        let source = colors.isEmpty ? [Color.gray] : colors
        let indices: [Int]
        switch mesh {
        case .cosmos:
            indices = [0, 0, 1, 0, 2, 1, 0, 0, 1]
        case .bloom:
            indices = [0, 0, 0, 1, 2, 0, 1, 2, 0]
        case .ribbon:
            indices = [0, 0, 0, 0, 1, 0, 1, 2, 2]
        case .orbit:
            indices = [2, 1, 0, 1, 0, 0, 0, 0, 1]
        case nil, .haze, .wave, .tide, .gleam, .blush, .citrus, .glow, .beam, .silk, .iris:
            return legacyVertices(from: source)
        }
        return indices.map { source[$0 % source.count] }
    }

    private static func legacyVertices(from source: [Color]) -> [Color] {
        if source.count == 1 {
            return Array(repeating: source[0], count: 9)
        }
        if source.count == 2 {
            let a = source[0], b = source[1]
            return [
                a, b, a,
                b, a, b,
                a, b, a
            ]
        }
        if source.count == 3 {
            let a = source[0], b = source[1], c = source[2]
            return [
                a, b, c,
                b, c, a,
                c, a, b
            ]
        }
        return (0..<9).map { source[$0 % source.count] }
    }
}

/// Bezier meshes painted to match the preset references. Corners stay pinned so the fill covers the widget.
@available(iOS 18.0, *)
private struct DesignedMeshFill: View {
    let variant: WidgetMeshVariant
    var lightened = false

    var body: some View {
        let grid = Self.grid(for: variant)
        let colors = lightened ? grid.colors.map(ShareGradientLighten.color) : grid.colors
        MeshGradient(
            width: grid.width,
            height: grid.height,
            bezierPoints: grid.points,
            colors: colors,
            background: colors.first ?? .clear,
            smoothsColors: true,
            colorSpace: .perceptual
        )
    }

    private static func grid(for variant: WidgetMeshVariant) -> (width: Int, height: Int, points: [MeshGradient.BezierPoint], colors: [Color]) {
        let rows: [[Vertex]]
        let hx: Float
        let hy: Float
        switch variant {
        case .haze:
            hx = 0.1
            hy = 0.08
            rows = [
                [Vertex(0, 0, 0xEDE4FF), Vertex(0.36, 0, 0xF3E8FF), Vertex(0.68, 0, 0xE9D5FF), Vertex(1, 0, 0xFDBA74)],
                [Vertex(0, 0.32, 0xFB923C), Vertex(0.22, 0.46, 0xFED7AA), Vertex(0.64, 0.34, 0xDDD6FE), Vertex(1, 0.40, 0xF5D0FE)],
                [Vertex(0, 0.64, 0xF97316), Vertex(0.38, 0.78, 0xFB923C), Vertex(0.72, 0.62, 0xFECACA), Vertex(1, 0.70, 0xE9D5FF)],
                [Vertex(0, 1, 0xE9D5FF), Vertex(0.32, 1, 0xFB923C), Vertex(0.66, 1, 0xF97316), Vertex(1, 1, 0xF5D0FE)]
            ]
        case .wave:
            hx = 0.12
            hy = 0.07
            rows = [
                [Vertex(0, 0, 0xFFB067), Vertex(0.34, 0, 0xFFE6C4), Vertex(0.67, 0, 0xFFD8B0), Vertex(1, 0, 0xFF2E6A)],
                [Vertex(0, 0.22, 0xFF8A3C), Vertex(0.30, 0.42, 0xFFE14A), Vertex(0.68, 0.30, 0xFFC44A), Vertex(1, 0.18, 0xFF4A3A)],
                [Vertex(0, 0.58, 0xFF3D6A), Vertex(0.36, 0.78, 0xFFCC33), Vertex(0.70, 0.64, 0xFF7A30), Vertex(1, 0.50, 0xFF2A62)],
                [Vertex(0, 1, 0xFF1F6A), Vertex(0.34, 1, 0xFF2D78), Vertex(0.67, 1, 0xFF2458), Vertex(1, 1, 0xFF3A6E)]
            ]
        case .tide:
            hx = 0.1
            hy = 0.05
            rows = [
                [Vertex(0, 0, 0xD5FFFB), Vertex(0.34, 0, 0x7DD3FC), Vertex(0.67, 0, 0x3B82F6), Vertex(1, 0, 0x1D4ED8)],
                [Vertex(0, 0.26, 0xA5F3FC), Vertex(0.28, 0.34, 0x38BDF8), Vertex(0.66, 0.28, 0x2563EB), Vertex(1, 0.22, 0x1E40AF)],
                [Vertex(0, 0.72, 0x7A3A62), Vertex(0.40, 0.48, 0x6B3058), Vertex(0.72, 0.58, 0x3730A3), Vertex(1, 0.66, 0x2563EB)],
                [Vertex(0, 1, 0x5C2A52), Vertex(0.34, 1, 0x4C1D6B), Vertex(0.67, 1, 0x1E3A8A), Vertex(1, 1, 0x3B82F6)]
            ]
        case .gleam:
            hx = 0.1
            hy = 0.08
            rows = [
                [Vertex(0, 0, 0x3B0764), Vertex(0.34, 0, 0x4C1D95), Vertex(0.67, 0, 0x6D28D9), Vertex(1, 0, 0x7E22CE)],
                [Vertex(0, 0.34, 0x5B21B6), Vertex(0.30, 0.42, 0x7C3AED), Vertex(0.70, 0.30, 0xC026D3), Vertex(1, 0.36, 0xD946EF)],
                [Vertex(0, 0.66, 0x4338CA), Vertex(0.36, 0.72, 0x6366F1), Vertex(0.68, 0.60, 0xA855F7), Vertex(1, 0.64, 0xC026D3)],
                [Vertex(0, 1, 0x1D4ED8), Vertex(0.34, 1, 0x2563EB), Vertex(0.67, 1, 0x4F46E5), Vertex(1, 1, 0x6D28D9)]
            ]
        case .blush:
            hx = 0.12
            hy = 0.09
            rows = [
                [Vertex(0, 0, 0xF6D5E2), Vertex(0.36, 0, 0xD7B6C8), Vertex(0.68, 0, 0xC3B4C8), Vertex(1, 0, 0xCDC6D6)],
                [Vertex(0, 0.34, 0xE48BB4), Vertex(0.26, 0.46, 0xC97AA6), Vertex(0.66, 0.32, 0xB48CB4), Vertex(1, 0.38, 0xC4A9C4)],
                [Vertex(0, 0.66, 0xE072A2), Vertex(0.40, 0.74, 0xD84E92), Vertex(0.72, 0.60, 0xA84686), Vertex(1, 0.68, 0xB47AAB)],
                [Vertex(0, 1, 0xE4C6D2), Vertex(0.34, 1, 0xE8A8C0), Vertex(0.68, 1, 0xC43C88), Vertex(1, 1, 0xA65C98)]
            ]
        case .citrus:
            hx = 0.18
            hy = 0.12
            rows = [
                [Vertex(0, 0, 0x0E2F6E), Vertex(0.36, 0, 0x143878), Vertex(0.68, 0, 0x0C2458), Vertex(1, 0, 0x081848)],
                [Vertex(0, 0.18, 0x3A88B0), Vertex(0.32, 0.26, 0x2A6CB8), Vertex(0.64, 0.16, 0x68D0C8), Vertex(1, 0.22, 0xB8EC68)],
                [Vertex(0, 0.40, 0x8ED8A8), Vertex(0.30, 0.46, 0xC4F24C), Vertex(0.62, 0.36, 0xD2F45C), Vertex(1, 0.42, 0xC8F050)],
                [Vertex(0, 0.64, 0xB0F058), Vertex(0.38, 0.72, 0xE4F8C8), Vertex(0.72, 0.60, 0xD4F070), Vertex(1, 0.68, 0xC8E8B0)],
                [Vertex(0, 1, 0xC6F25C), Vertex(0.34, 1, 0xD8F498), Vertex(0.68, 1, 0xE8F4D4), Vertex(1, 1, 0xDCE6DC)]
            ]
        case .glow:
            hx = 0.11
            hy = 0.09
            rows = [
                [Vertex(0, 0, 0xF0E6DE), Vertex(0.34, 0, 0xF2E8E2), Vertex(0.67, 0, 0xF4F0EC), Vertex(1, 0, 0xF7F8F8)],
                [Vertex(0, 0.26, 0xE25830), Vertex(0.28, 0.34, 0xE88848), Vertex(0.64, 0.28, 0xE8C8B0), Vertex(1, 0.30, 0xF3F1EE)],
                [Vertex(0, 0.50, 0x9A3038), Vertex(0.32, 0.48, 0xC47878), Vertex(0.66, 0.52, 0xE4D8D6), Vertex(1, 0.50, 0xF0EEEC)],
                [Vertex(0, 0.74, 0x2C5278), Vertex(0.30, 0.70, 0x5C90B8), Vertex(0.66, 0.72, 0xC5D5E4), Vertex(1, 0.74, 0xE8EEF2)],
                [Vertex(0, 1, 0x6AACE0), Vertex(0.34, 1, 0x7EB6E6), Vertex(0.67, 1, 0xC5D8EA), Vertex(1, 1, 0xEAF1F6)]
            ]
        case .beam:
            hx = 0.07
            hy = 0.06
            rows = [
                [Vertex(0, 0, 0xC46A28), Vertex(0.34, 0, 0xD88233), Vertex(0.67, 0, 0xD2702D), Vertex(1, 0, 0xC87230)],
                [Vertex(0, 0.24, 0x6A4014), Vertex(0.32, 0.22, 0xE0A848), Vertex(0.68, 0.24, 0xD89840), Vertex(1, 0.24, 0x704418)],
                [Vertex(0, 0.48, 0x1C242C), Vertex(0.34, 0.46, 0xF0E0B8), Vertex(0.66, 0.48, 0xE8D8B0), Vertex(1, 0.48, 0x222A32)],
                [Vertex(0, 0.72, 0x101828), Vertex(0.34, 0.68, 0x3D88C9), Vertex(0.68, 0.70, 0x3E8CC8), Vertex(1, 0.72, 0x121A30)],
                [Vertex(0, 1, 0x080303), Vertex(0.34, 1, 0x12102A), Vertex(0.67, 1, 0x141028), Vertex(1, 1, 0x070403)]
            ]
        case .silk:
            hx = 0.13
            hy = 0.10
            rows = [
                [Vertex(0, 0, 0xE24A42), Vertex(0.32, 0, 0xC22840), Vertex(0.66, 0, 0x5A30B8), Vertex(1, 0, 0x3E34E4)],
                [Vertex(0, 0.24, 0xD86858), Vertex(0.30, 0.20, 0xC84858), Vertex(0.68, 0.30, 0x5A50D8), Vertex(1, 0.22, 0x7C90EC)],
                [Vertex(0, 0.48, 0x4A28C4), Vertex(0.36, 0.44, 0x8A78C0), Vertex(0.70, 0.42, 0xD4E8F4), Vertex(1, 0.48, 0xE6F2F8)],
                [Vertex(0, 0.74, 0x160548), Vertex(0.30, 0.78, 0x180840), Vertex(0.68, 0.68, 0xC8E0F4), Vertex(1, 0.76, 0xA4B4F0)],
                [Vertex(0, 1, 0x120438), Vertex(0.34, 1, 0x130438), Vertex(0.68, 1, 0x220C70), Vertex(1, 1, 0x3C1EC4)]
            ]
        case .iris:
            hx = 0.12
            hy = 0.09
            rows = [
                [Vertex(0, 0, 0x963E21), Vertex(0.34, 0, 0x8B2A2E), Vertex(0.67, 0, 0x34237E), Vertex(1, 0, 0x393A98)],
                [Vertex(0, 0.28, 0x714273), Vertex(0.32, 0.26, 0x89304F), Vertex(0.66, 0.32, 0x4E529D), Vertex(1, 0.24, 0x6F82A8)],
                [Vertex(0, 0.52, 0x4231A3), Vertex(0.36, 0.48, 0x593384), Vertex(0.68, 0.46, 0x8896B2), Vertex(1, 0.50, 0xA5B2B8)],
                [Vertex(0, 0.74, 0x2B1282), Vertex(0.34, 0.70, 0x8C89B1), Vertex(0.68, 0.74, 0xB9C1C5), Vertex(1, 0.76, 0xB9C4C6)],
                [Vertex(0, 1, 0x130639), Vertex(0.34, 1, 0x130638), Vertex(0.68, 1, 0x9FB3DB), Vertex(1, 1, 0x655FD6)]
            ]
        case .cosmos, .bloom, .ribbon, .orbit:
            rows = []
            hx = 0.1
            hy = 0.08
        }
        return meshGrid(rows: rows, hx: hx, hy: hy)
    }

    private static func meshGrid(
        rows: [[Vertex]],
        hx: Float,
        hy: Float
    ) -> (width: Int, height: Int, points: [MeshGradient.BezierPoint], colors: [Color]) {
        let height = rows.count
        let width = rows.first?.count ?? 0
        var points: [MeshGradient.BezierPoint] = []
        var colors: [Color] = []
        points.reserveCapacity(width * height)
        colors.reserveCapacity(width * height)
        for row in rows {
            for vertex in row {
                points.append(
                    MeshGradient.BezierPoint(
                        position: SIMD2(vertex.x, vertex.y),
                        leadingControlPoint: SIMD2(vertex.x - hx, vertex.y),
                        topControlPoint: SIMD2(vertex.x, vertex.y - hy),
                        trailingControlPoint: SIMD2(vertex.x + hx, vertex.y),
                        bottomControlPoint: SIMD2(vertex.x, vertex.y + hy)
                    )
                )
                colors.append(vertex.color)
            }
        }
        return (width, height, points, colors)
    }

    private struct Vertex {
        var x: Float
        var y: Float
        var hex: UInt32
        var color: Color {
            Color(
                .sRGB,
                red: Double((hex >> 16) & 0xFF) / 255,
                green: Double((hex >> 8) & 0xFF) / 255,
                blue: Double(hex & 0xFF) / 255
            )
        }

        init(_ x: Float, _ y: Float, _ hex: UInt32) {
            self.x = x
            self.y = y
            self.hex = hex
        }
    }
}

private struct AppearanceSurfaceModifier: ViewModifier {
    let shape: WidgetSurfaceShape
    let useWidgetSurface: Bool
    let clearContainerBackground: Bool

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if useWidgetSurface {
            widgetSurface(content)
        } else {
            appSurface(content)
        }
    }

    @ViewBuilder
    private func widgetSurface(_ content: Content) -> some View {
        // iOS 17+: `containerBackground` must live on the Widget entry root
        // (`WidgetEntryView`); nesting it here is ignored and triggers
        // "Please adopt containerBackground API" on the Home Screen.
        if #available(iOS 17.0, *) {
            content
        } else if clearContainerBackground {
            content
        } else {
            content.background(Color("WidgetBackground"))
        }
    }

    @ViewBuilder
    private func appSurface(_ content: Content) -> some View {
        switch shape {
        case .circle:
            content.shadow(color: shadowColor, radius: 12, x: 0, y: 4)
        case .roundedRect:
            content
                .clipShape(RoundedRectangle(cornerRadius: appCorner, style: .continuous))
                .shadow(color: shadowColor, radius: 12, x: 0, y: 4)
        case .rectangle:
            content
                .background {
                    RoundedRectangle(cornerRadius: appCorner, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemGroupedBackground))
                        .overlay {
                            RoundedRectangle(cornerRadius: appCorner, style: .continuous)
                                .strokeBorder(borderColor, lineWidth: 1)
                        }
                }
                .clipShape(RoundedRectangle(cornerRadius: appCorner, style: .continuous))
                .shadow(color: shadowColor, radius: 12, x: 0, y: 4)
        }
    }

    private var appCorner: CGFloat {
        if #available(iOS 26.0, *) { return 36 }
        return 24
    }

    private var shadowColor: Color {
        colorScheme == .dark ? Color.black.opacity(0.55) : Color.black.opacity(0.1)
    }

    private var borderColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.1) : Color.black.opacity(0.06)
    }
}

private extension Color {
    init?(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        guard cleaned.count == 6 || cleaned.count == 8,
              let value = UInt64(cleaned, radix: 16)
        else { return nil }

        let hasAlpha = cleaned.count == 8
        let a = hasAlpha ? Double((value & 0xFF000000) >> 24) / 255 : 1
        let r = Double((value & 0x00FF0000) >> 16) / 255
        let g = Double((value & 0x0000FF00) >> 8) / 255
        let b = Double(value & 0x000000FF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}
