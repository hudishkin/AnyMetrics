import SwiftUI

extension ImportMetricView {

    enum Constants {
        static let contentSpacing: CGFloat = 8
        static let sectionSpacing: CGFloat = 12
        static let horizontalPadding: CGFloat = 16
        static let cardCorner: CGFloat = 18
        static let buttonCorner: CGFloat = 30
        static let editorCorner: CGFloat = 18

        static let textColor = AnyMetricsAsset.Assets.baseText.swiftUIColor
        static let secondaryColor = AnyMetricsAsset.Assets.secondaryText.swiftUIColor
        static let cardBackground = AnyMetricsAsset.Assets.galleryItemBackground.swiftUIColor
        static let buttonBackground = AnyMetricsAsset.Assets.galleryItemBackground.swiftUIColor
        static let successColor = Color.green
        static let warningColor = Color.orange
        static let errorColor = AnyMetricsAsset.Assets.red.swiftUIColor

        static let fontSecondaryButton = Font.system(size: 16, weight: .medium, design: .default)
        static let fontStatus = Font.system(size: 15, weight: .medium, design: .default)
        static let fontInfo = Font.system(size: 13, weight: .regular, design: .default)
        static let fontCaption = Font.system(size: 12, weight: .regular, design: .default)
        static let fontEditor = Font.system(.body, design: .monospaced)
    }
}
