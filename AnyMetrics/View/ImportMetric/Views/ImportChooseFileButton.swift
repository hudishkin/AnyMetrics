import SwiftUI
import AnyMetricsShared

extension ImportMetricView {

    struct ChooseFileButton: View {
        var action: () -> Void

        var body: some View {
            Button(action: action) {
                HStack(spacing: 8) {
                    Image(systemName: "doc.badge.plus")
                        .font(.system(size: 15, weight: .medium))
                    Text(AnyMetricsStrings.Import.chooseFile)
                        .font(Constants.fontSecondaryButton)
                }
                .foregroundColor(Constants.textColor)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Constants.buttonBackground)
                .cornerRadius(Constants.buttonCorner)
            }
        }
    }
}
