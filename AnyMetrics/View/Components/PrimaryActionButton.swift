import SwiftUI
import AnyMetricsShared

/// Full-width brand CTA: `baseText` fill, `addMetricTint` label, continuous 30pt corners.
struct PrimaryActionButton: View {

    private enum Style {
        static let cornerRadius: CGFloat = 30
        static let verticalPadding: CGFloat = 16
        static let disabledOpacity: CGFloat = 0.45
        static let font = Font.system(size: 17, weight: .semibold, design: .default)
        static let background = AnyMetricsAsset.Assets.baseText.swiftUIColor
        static let label = AnyMetricsAsset.Assets.addMetricTint.swiftUIColor
    }

    let title: String
    var isEnabled: Bool = true
    var isLoading: Bool = false
    var accessibilityIdentifier: String? = nil
    let action: () -> Void

    var body: some View {
        Button {
            ImpactHelper.impactButton()
            action()
        } label: {
            ZStack {
                Text(title)
                    .opacity(isLoading ? 0 : 1)
                if isLoading {
                    ProgressView()
                        .tint(Style.label)
                }
            }
            .font(Style.font)
            .foregroundColor(Style.label)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Style.verticalPadding)
            .background(Style.background.opacity(isEnabled || isLoading ? 1 : Style.disabledOpacity))
            .clipShape(RoundedRectangle(cornerRadius: Style.cornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled || isLoading)
        .modifier(OptionalAccessibilityIdentifier(accessibilityIdentifier))
    }
}

private struct OptionalAccessibilityIdentifier: ViewModifier {
    let identifier: String?

    init(_ identifier: String?) {
        self.identifier = identifier
    }

    func body(content: Content) -> some View {
        if let identifier, !identifier.isEmpty {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}
