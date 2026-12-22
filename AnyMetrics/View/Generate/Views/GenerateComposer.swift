import SwiftUI

struct GenerateComposer: View {
    private typealias Constants = GenerateMetricView.Constants
    @Environment(\.dynamicTypeSize) private var typeSize

    @Binding var text: String
    var isFocused: FocusState<Bool>.Binding
    var placeholder: String
    var fieldIdentifier: String
    var onSend: () -> Void

    private var canSend: Bool {
        let prompt = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !prompt.isEmpty && prompt.count <= GenerationJobService.maximumPromptLength
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Constants.composerCorner, style: .continuous)
        HStack(alignment: .bottom, spacing: 6) {
            TextField(placeholder, text: $text, prompt: Text(placeholder).foregroundColor(.secondary), axis: .vertical)
                .textFieldStyle(.plain)
                .font(Constants.inputFont)
                .foregroundColor(Constants.textColor)
                .focused(isFocused)
                .lineLimit(1...(typeSize.isAccessibilitySize ? 2 : Constants.composerMaxLines))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 16)
                .padding(.vertical, 11)
                .frame(minHeight: 48)
                .accessibilityIdentifier(fieldIdentifier)

            Button(action: onSend) {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Constants.sendIconColor)
                    .frame(width: Constants.sendButtonSize, height: Constants.sendButtonSize)
                    .background(Circle().fill(canSend ? Constants.textColor : Constants.sendDisabledFill))
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
                    .animation(.easeOut(duration: 0.12), value: canSend)
            }
            .buttonStyle(GeneratePressStyle())
            .disabled(!canSend)
            .accessibilityIdentifier("generate.send")
            .accessibilityLabel(AnyMetricsStrings.Generate.send)
        }
        .background(shape.fill(Color(uiColor: .systemBackground)))
        .overlay {
            AIGradientBorder(cornerRadius: Constants.composerCorner, animated: false)
        }
        .clipShape(shape)
        .padding(.horizontal, 16)
    }
}

struct GeneratePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.78 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: configuration.isPressed ? 0.1 : 0.16), value: configuration.isPressed)
    }
}

/// Full-width button that takes the composer's place: Try again, Generate New.
struct GenerateDockButton: View {
    var title: String
    var identifier: String
    var action: () -> Void

    var body: some View {
        Button {
            ImpactHelper.impactButton()
            action()
        } label: {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundColor(GenerateMetricView.Constants.textColor)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .frame(minHeight: 48)
                .background(
                    RoundedRectangle(cornerRadius: GenerateMetricView.Constants.composerCorner, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemFill))
                )
        }
        .buttonStyle(GeneratePressStyle())
        .padding(.horizontal, 16)
        .accessibilityIdentifier(identifier)
    }
}

/// Example prompts above an empty composer.
struct GenerateExamples: View {
    var examples: [GenerateMetricView.ExamplePrompt]
    var onSelect: (GenerateMetricView.ExamplePrompt) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var heightClass

    var body: some View {
        let rows = heightClass == .compact || typeSize.isAccessibilitySize ? 1 : 2
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: GenerateMetricView.Constants.chipSpacing) {
                        ForEach(examples.indices.filter { $0 % rows == row }, id: \.self) { index in
                            exampleButton(examples[index])
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func exampleButton(_ example: GenerateMetricView.ExamplePrompt) -> some View {
        Button {
            ImpactHelper.impactLight()
            onSelect(example)
        } label: {
            HStack(spacing: 6) {
                Text(example.emoji)
                Text(example.title)
                    .lineLimit(1)
            }
            .font(GenerateMetricView.Constants.chipFont)
            .foregroundColor(GenerateMetricView.Constants.textColor)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Capsule().fill(GenerateMetricView.Constants.chipFill))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(GeneratePressStyle())
        .accessibilityIdentifier("generate.example.\(example.id)")
    }
}

/// Pinned metric being updated via AI. Replaces example prompts.
struct GenerateSourceMetricChip: View {
    var title: String

    var body: some View {
        HStack {
            HStack(spacing: 6) {
                Image(systemName: "link")
                    .font(.system(size: 13, weight: .semibold))
                Text(title)
                    .lineLimit(1)
            }
            .font(GenerateMetricView.Constants.chipFont)
            .foregroundColor(GenerateMetricView.Constants.textColor)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Capsule().fill(GenerateMetricView.Constants.chipFill))
            .accessibilityIdentifier("generate.sourceMetric")

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .fixedSize(horizontal: false, vertical: true)
    }
}
