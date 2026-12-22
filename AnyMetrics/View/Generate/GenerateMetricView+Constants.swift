import SwiftUI

extension GenerateMetricView {
    enum Constants {
        static let robotMaxSize: CGFloat = 158
        static let robotMinSize: CGFloat = 88
        static let robotHeightShare: CGFloat = 0.32
        static let bubbleOverlapShare: CGFloat = 0.22
        static let horizontalPadding: CGFloat = 20
        static let chipSpacing: CGFloat = 8
        static let glowHeight: CGFloat = 480
        static let glowOpacity: CGFloat = 0.5
        /// Over black the pastel mesh reads as a bright patch, so it stays dim and fades over the full height.
        static let glowOpacityDark: CGFloat = 0.24
        static let composerCorner: CGFloat = 26
        static let composerMaxLines = 5
        static let sendButtonSize: CGFloat = 36

        static let examplesFont = Font.footnote
        static let chipFont = Font.subheadline
        static let inputFont = Font.body
        static let bubbleFont = Font.subheadline

        static let textColor = AnyMetricsAsset.Assets.baseText.swiftUIColor
        static let secondaryColor = AnyMetricsAsset.Assets.secondaryText.swiftUIColor
        static let sendIconColor = AnyMetricsAsset.Assets.addMetricTint.swiftUIColor
        static let sendDisabledFill = AnyMetricsAsset.Assets.secondaryText.swiftUIColor.opacity(0.35)
        static let chipFill = AnyMetricsAsset.Assets.secondaryText.swiftUIColor.opacity(0.14)

        /// Leaves the bubble's own padding and a small screen margin, then gives the rest to the text.
        static func textWidth(in width: CGFloat) -> CGFloat {
            min(460, max(1, width - 80))
        }
    }
}
