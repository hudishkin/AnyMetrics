import SwiftUI
import UIKit

/// The user's lines, pinned to the bottom. The newest sits in front, older ones recede up the lane.
struct GenerateMessageLane: View {
    struct Line: Identifiable {
        let index: Int
        let text: String
        var id: Int { index }
    }

    var lines: [Line]
    /// Scrolls the newest line into front when it changes.
    var scrollKey: [String]
    var speech: Animation
    /// Bumps when the screen around the lane is tapped, so an open menu closes.
    var dismissToken: Int
    @State
    private var openLineID: Int?
    /// The screen tap that opened the menu also reaches the lane. Ignore that one close.
    @State
    private var ignoreNextDismiss = false
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    var body: some View {
        GeometryReader { lane in
            let frontInset = CGFloat(28)
            ScrollViewReader { scroller in
                ScrollView(showsIndicators: false) {
                    BottomPinLayout(minHeight: lane.size.height, spacing: -22, bottomInset: frontInset) {
                        ForEach(lines) { line in
                            userBubble(
                                line,
                                maxWidth: GenerateMetricView.Constants.textWidth(in: lane.size.width),
                                viewportHeight: lane.size.height,
                                frontInset: frontInset
                            )
                            .zIndex(openLineID == line.id ? 1_000 : Double(line.index))
                            .id(line.id)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .animation(speech, value: lines.count)
                    .background(ImmediateScrollTouches())
                    .background {
                        if openLineID != nil {
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture(perform: closeMenu)
                        }
                    }
                }
                .coordinateSpace(name: ScrollDepth.space)
                .onAppear {
                    scrollToFront(scroller)
                }
                .onChange(of: scrollKey) { _ in
                    openLineID = nil
                    withAnimation(speech) {
                        scrollToFront(scroller)
                    }
                }
                .onChange(of: dismissToken) { _ in
                    if ignoreNextDismiss {
                        ignoreNextDismiss = false
                        return
                    }
                    guard openLineID != nil else { return }
                    closeMenu()
                }
            }
        }
    }

    private func scrollToFront(_ scroller: ScrollViewProxy) {
        guard let last = lines.last else { return }
        scroller.scrollTo(last.id, anchor: .bottom)
    }

    private var menuSpring: Animation {
        reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.32, dampingFraction: 0.76)
    }

    private var menuTransition: AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.9, anchor: .bottom).combined(with: .opacity)
    }

    private func userBubble(_ line: Line, maxWidth: CGFloat, viewportHeight: CGFloat, frontInset: CGFloat) -> some View {
        let open = openLineID == line.id
        return UserLineBubble(text: line.text, maxWidth: maxWidth) {
            toggleMenu(line.id)
        }
        .scrollDepth(viewportHeight: viewportHeight, frontInset: frontInset)
        .overlay(alignment: .top) {
            if open {
                UserLineMenu {
                    copy(line.text)
                }
                .fixedSize()
                .alignmentGuide(.top) { $0[.bottom] + 8 }
                .transition(menuTransition)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .transition(.opacity)
        .accessibilityIdentifier("generate.sent.\(line.index)")
    }

    private func toggleMenu(_ id: Int) {
        resignKeyboard()
        let opening = openLineID != id
        if opening {
            ignoreNextDismiss = true
            DispatchQueue.main.async {
                ignoreNextDismiss = false
            }
        }
        withAnimation(menuSpring) {
            openLineID = opening ? id : nil
        }
    }

    private func copy(_ text: String) {
        UIPasteboard.general.string = text
        ImpactHelper.impactLight()
        closeMenu()
    }

    private func closeMenu() {
        resignKeyboard()
        withAnimation(menuSpring) {
            openLineID = nil
        }
    }

    private func resignKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

/// Shrinks while the finger is down. The menu opens when the press ends.
private struct UserLineBubble: View {
    var text: String
    var maxWidth: CGFloat
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            SpeechBubble(
                side: .bottomCenter,
                role: .user,
                tilt: .zero,
                maxWidth: maxWidth
            ) {
                Text(text)
                    .font(GenerateMetricView.Constants.bubbleFont)
                    .foregroundColor(GenerateMetricView.Constants.textColor)
                    .multilineTextAlignment(.leading)
            }
        }
        .buttonStyle(UserBubblePressStyle(scale: 0.95))
    }
}

private struct UserLineMenu: View {
    var action: () -> Void
    @Environment(\.colorScheme)
    private var colorScheme

    var body: some View {
        Button(action: action) {
            Label(AnyMetricsStrings.Generate.copy, systemImage: "doc.on.clipboard")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(GenerateMetricView.Constants.textColor)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background {
                    let style = SpeechBubbleStyle.style(role: .user, scheme: colorScheme)
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(LinearGradient(colors: style.fill, startPoint: .top, endPoint: .bottom))
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(style.stroke, lineWidth: 0.75)
                        }
                        .shadow(color: style.shadow, radius: 16, y: 8)
                }
        }
        .buttonStyle(UserBubblePressStyle(scale: 0.97))
        .accessibilityIdentifier("generate.copy")
    }
}

/// Press scale. A drag that turns into a scroll cancels it before the menu opens.
private struct UserBubblePressStyle: ButtonStyle {
    var scale: CGFloat
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
            .animation(
                reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.72),
                value: configuration.isPressed
            )
    }
}

/// A scroll view waits before delivering a touch, so a tap never shows the shrink. Delivering it immediately lets the bubble react on contact, and a drag still cancels into a scroll.
private struct ImmediateScrollTouches: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        DispatchQueue.main.async {
            var current: UIView? = view
            while let next = current?.superview {
                if let scroll = next as? UIScrollView {
                    scroll.delaysContentTouches = false
                    return
                }
                current = next
            }
        }
    }
}

/// One bubble for every robot line. It squeezes toward the tail while the old text clears, then springs to the new size.
struct RobotLineBubble: View {
    var text: String
    var options: [String] = []
    /// Grounded clarify previews keyed by option label. Absent for key-offer / free-text questions.
    var optionPreviews: [BuilderAPI.QuestionOptionPreview] = []
    var textHidden: Bool
    var squeezed: Bool
    var maxWidth: CGFloat
    var onSelectOption: ((String) -> Void)? = nil

    @State
    private var presentedPreview: OptionPreviewSheetItem?

    var body: some View {
        SpeechBubble(
            side: .topCenter,
            role: .robot,
            tilt: .zero,
            maxWidth: maxWidth
        ) {
            VStack(spacing: options.isEmpty ? 0 : 12) {
                Text(text)
                    .font(GenerateMetricView.Constants.bubbleFont)
                    .foregroundColor(GenerateMetricView.Constants.textColor)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity)

                if !options.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                            optionCard(
                                option,
                                preview: optionPreviews.first { $0.option == option },
                                index: index
                            )
                        }
                    }
                }
            }
            .blur(radius: textHidden ? 5 : 0)
            .opacity(textHidden ? 0 : 1)
        }
        .scaleEffect(squeezed ? 0.95 : 1, anchor: .top)
        .sheet(item: $presentedPreview) { item in
            OptionPreviewSheet(
                option: item.option,
                preview: item.preview,
                onConfirm: {
                    presentedPreview = nil
                    onSelectOption?(item.option)
                }
            )
        }
    }

    @ViewBuilder
    private func optionCard(
        _ option: String,
        preview: BuilderAPI.QuestionOptionPreview?,
        index: Int
    ) -> some View {
        let snippet = preview?.snippet?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let hasSnippet = snippet.map { !$0.isEmpty } ?? false
        let previewURL = preview.flatMap { URL(string: $0.url) }
        let host = previewURL.flatMap(Self.displayHost(for:))
        let hasPreview = previewURL != nil || hasSnippet

        HStack(alignment: .center, spacing: 12) {
            Button {
                onSelectOption?(option)
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    optionIcon(host: host)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(option)
                            .font(GenerateMetricView.Constants.chipFont)
                            .fontWeight(.semibold)
                            .foregroundColor(GenerateMetricView.Constants.textColor)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if let snippet, hasSnippet {
                            Text(snippet)
                                .font(.system(size: 13, weight: .regular))
                                .foregroundColor(GenerateMetricView.Constants.secondaryColor)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else if let host {
                            Text(host)
                                .font(.system(size: 13, weight: .regular))
                                .foregroundColor(GenerateMetricView.Constants.secondaryColor)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.leading, 12)
                .padding(.vertical, 12)
                .padding(.trailing, hasPreview ? 4 : 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(UserBubblePressStyle(scale: 0.98))
            .disabled(textHidden || onSelectOption == nil)
            .accessibilityIdentifier("generate.option.\(index)")

            if hasPreview, let preview {
                Button {
                    presentedPreview = OptionPreviewSheetItem(option: option, preview: preview)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundColor(GenerateMetricView.Constants.secondaryColor)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(UserBubblePressStyle(scale: 0.97))
                .disabled(textHidden)
                .padding(.trailing, 8)
                .accessibilityIdentifier("generate.option.preview.\(index)")
                .accessibilityLabel(AnyMetricsStrings.Generate.Option.preview)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(GenerateMetricView.Constants.chipFill)
        )
    }

    private func optionIcon(host: String?) -> some View {
        let symbol = Self.optionSymbol(host: host)
        return Image(systemName: symbol)
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(GenerateMetricView.Constants.secondaryColor)
            .frame(width: 36, height: 36)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(uiColor: .tertiarySystemFill))
            )
            .accessibilityHidden(true)
    }

    private static func optionSymbol(host: String?) -> String {
        guard let host else { return "globe" }
        let value = host.lowercased()
        if value.contains("github") { return "chevron.left.forwardslash.chevron.right" }
        if value.contains("nasa") || value.contains("space") || value.contains("open-notify") {
            return "moon.stars"
        }
        if value.contains("coin") || value.contains("crypto") || value.contains("binance") {
            return "bitcoinsign.circle"
        }
        return "globe"
    }

    private static func displayHost(for url: URL) -> String? {
        guard let host = url.host?.trimmingCharacters(in: .whitespacesAndNewlines), !host.isEmpty else {
            return nil
        }
        if host.hasPrefix("www.") {
            return String(host.dropFirst(4))
        }
        return host
    }
}

private struct OptionPreviewSheetItem: Identifiable {
    var id: String { option }
    var option: String
    var preview: BuilderAPI.QuestionOptionPreview
}

private struct OptionPreviewSheet: View {
    var option: String
    var preview: BuilderAPI.QuestionOptionPreview
    var onConfirm: () -> Void

    @Environment(\.dismiss)
    private var dismiss

    private var previewURL: URL? { URL(string: preview.url) }
    private var host: String? { previewURL.flatMap(Self.displayHost(for:)) }
    private var snippet: String {
        preview.snippet?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
    private var usesCodeFont: Bool {
        let trimmed = snippet.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") || trimmed.hasPrefix("<") {
            return true
        }
        return trimmed.contains("\n") && (trimmed.contains(":") || trimmed.contains("="))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !snippet.isEmpty {
                        Text(snippet)
                            .font(
                                usesCodeFont
                                    ? .system(size: 14, weight: .regular, design: .monospaced)
                                    : GenerateMetricView.Constants.bubbleFont
                            )
                            .foregroundColor(GenerateMetricView.Constants.textColor)
                            .multilineTextAlignment(.leading)
                            .lineSpacing(usesCodeFont ? 1 : 3)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if let previewURL, let host {
                        Link(destination: previewURL) {
                            Label(host, systemImage: "link")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(GenerateMetricView.Constants.secondaryColor)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    Button(action: onConfirm) {
                        Text(AnyMetricsStrings.Generate.Option.confirm)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(GenerateMetricView.Constants.sendIconColor)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(GenerateMetricView.Constants.textColor))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                    .accessibilityIdentifier("generate.option.confirm")
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Color(uiColor: .systemBackground))
            .navigationTitle(option)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AnyMetricsStrings.Common.close) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private static func displayHost(for url: URL) -> String? {
        guard let host = url.host?.trimmingCharacters(in: .whitespacesAndNewlines), !host.isEmpty else {
            return nil
        }
        if host.hasPrefix("www.") {
            return String(host.dropFirst(4))
        }
        return host
    }
}

/// Pins a short message stack to the bottom of the lane. A `Spacer` inside `ScrollView` collapses, which left the bubbles in the far zone.
private struct BottomPinLayout: Layout {
    var minHeight: CGFloat
    var spacing: CGFloat
    var bottomInset: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let content = contentHeight(width: width, subviews: subviews)
        return CGSize(width: width, height: max(minHeight, content + bottomInset))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let proposal = ProposedViewSize(width: bounds.width, height: nil)
        var y = bounds.maxY - bottomInset
        for subview in subviews.reversed() {
            let size = subview.sizeThatFits(proposal)
            y -= size.height
            subview.place(at: CGPoint(x: bounds.midX, y: y), anchor: .top, proposal: proposal)
            y -= spacing
        }
    }

    private func contentHeight(width: CGFloat, subviews: Subviews) -> CGFloat {
        let proposal = ProposedViewSize(width: width, height: nil)
        let heights = subviews.map { $0.sizeThatFits(proposal).height }
        return heights.reduce(0, +) + spacing * CGFloat(max(subviews.count - 1, 0))
    }
}
