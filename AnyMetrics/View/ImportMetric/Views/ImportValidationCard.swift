import SwiftUI
import AnyMetricsShared

extension ImportMetricView {

    struct ValidationCard: View {
        var validation: ValidationState
        var duplicateIdFound: Bool

        var body: some View {
            switch validation {
            case .idle:
                EmptyView()

            case .valid(let metric):
                validCard(metric)

            case .invalid(let message):
                Text(message)
                    .multilineTextAlignment(.center)
                    .font(Constants.fontStatus)
                    .foregroundColor(Constants.errorColor)
                    .frame(maxWidth: .infinity)
                    .padding(14)
                    .background(Constants.cardBackground)
                    .cornerRadius(Constants.cardCorner)
            }
        }

        private func validCard(_ metric: Metric) -> some View {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(Constants.successColor)
                    Text(AnyMetricsStrings.Import.Validation.valid)
                        .font(Constants.fontStatus)
                        .foregroundColor(Constants.successColor)
                }

                Group {
                    infoRow(label: AnyMetricsStrings.Import.Info.title, value: metric.title)
                    infoRow(label: AnyMetricsStrings.Import.Info.measure, value: metric.measure)
                    infoRow(label: AnyMetricsStrings.Import.Info.type, value: metric.type.rawValue)
                    if let url = metric.request?.url.absoluteString {
                        infoRow(label: "URL", value: url)
                    }
                    if metric.widgetAppearance != nil || metric.widgetDesign != nil {
                        infoRow(
                            label: AnyMetricsStrings.Import.Info.widgetStyle,
                            value: AnyMetricsStrings.Import.Info.included
                        )
                    }
                }
                .font(Constants.fontInfo)
                .foregroundColor(Constants.secondaryColor)

                if duplicateIdFound {
                    Divider()
                        .background(Constants.secondaryColor.opacity(0.3))

                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundColor(Constants.warningColor)
                        Text(AnyMetricsStrings.Import.Validation.duplicateId)
                            .font(Constants.fontCaption)
                            .foregroundColor(Constants.warningColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Constants.cardBackground)
            .cornerRadius(Constants.cardCorner)
        }

        private func infoRow(label: String, value: String) -> some View {
            HStack {
                Text(label + ":")
                    .fontWeight(.medium)
                Text(value)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
        }
    }
}
