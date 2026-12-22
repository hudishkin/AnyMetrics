import SwiftUI
import UIKit

/// Uses the conversation's scroll view, so older answers remain readable and tappable.
struct GenerateMessageLane: View {
    var lines: [String]
    var maxWidth: CGFloat

    var body: some View {
        VStack(spacing: 10) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, text in
                Menu {
                    Button {
                        UIPasteboard.general.string = text
                        ImpactHelper.impactLight()
                    } label: {
                        Label(AnyMetricsStrings.Generate.copy, systemImage: "doc.on.clipboard")
                    }
                    .accessibilityIdentifier("generate.copy")
                } label: {
                    SpeechBubble(side: .bottomCenter, role: .user, maxWidth: maxWidth) {
                        Text(text)
                            .font(GenerateMetricView.Constants.bubbleFont)
                            .foregroundColor(GenerateMetricView.Constants.textColor)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("generate.sent.\(index)")
            }
        }
        .padding(.bottom, 12)
    }
}

struct RobotLineBubble: View {
    var text: String
    var options: [String] = []
    /// Grounded clarify previews keyed by option label. Absent for key-offer / free-text questions.
    var optionPreviews: [BuilderAPI.QuestionOptionPreview] = []
    var refundedCredits: Int?
    var isWorking: Bool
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
            VStack(spacing: 12) {
                Text(text)
                    .font(GenerateMetricView.Constants.bubbleFont)
                    .foregroundColor(GenerateMetricView.Constants.textColor)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                    .animation(.easeOut(duration: 0.16), value: text)
                    .accessibilityIdentifier(isWorking ? "generate.waiting" : "generate.message")

                if let refundedCredits {
                    Label(
                        AnyMetricsStrings.Generate.refund(GenerationCountLabel.text(refundedCredits)),
                        systemImage: "arrow.uturn.backward.circle.fill"
                    )
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.primary.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("generate.refund")
                }

                if !options.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                            optionCard(
                                for: option,
                                preview: optionPreviews.first { $0.option == option },
                                index: index
                            )
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("generate.robot")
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

    private func optionCard(
        for option: String,
        preview: BuilderAPI.QuestionOptionPreview?,
        index: Int
    ) -> SpeechBubbleOptionCard {
        let snippet = preview?.snippet?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let hasSnippet = snippet.map { !$0.isEmpty } ?? false
        let previewURL = preview.flatMap { URL(string: $0.url) }
        let host = previewURL.flatMap(SpeechBubbleOptionCard.displayHost(for:))
        let hasPreview = preview != nil && (previewURL != nil || hasSnippet)

        return SpeechBubbleOptionCard(
            title: option,
            subtitle: hasSnippet ? snippet : host,
            symbolName: SpeechBubbleOptionCard.symbolName(forHost: host),
            subtitleLineLimit: hasSnippet ? 2 : 1,
            selectAccessibilityIdentifier: "generate.option.\(index)",
            previewAccessibilityIdentifier: hasPreview ? "generate.option.preview.\(index)" : nil,
            previewAccessibilityLabel: hasPreview ? AnyMetricsStrings.Generate.Option.preview : nil,
            onSelect: onSelectOption.map { action in { action(option) } },
            onPreview: hasPreview
                ? {
                    guard let preview else { return }
                    presentedPreview = OptionPreviewSheetItem(option: option, preview: preview)
                }
                : nil
        )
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
    private var host: String? { previewURL.flatMap(SpeechBubbleOptionCard.displayHost(for:)) }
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
}
