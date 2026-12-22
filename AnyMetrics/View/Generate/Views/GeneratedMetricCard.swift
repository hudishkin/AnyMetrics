import SwiftUI
import AnyMetricsShared

struct GeneratedMetricCard: View {
    var metric: Metric
    var size: CGFloat
    var source: BuilderAPI.MetricSource?
    var isSaved: Bool
    /// Shown under Add. Used when the draft still needs credentials.
    var note: String? = nil
    var onAdd: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            MetricContentView(metric: metric)
                .frame(width: size, height: size)
                .shadow(color: Color.black.opacity(0.16), radius: 22, x: 0, y: 14)
                .padding(.bottom, 6)
            if let source {
                sourceCaption(source)
            }
            addButton
            if let note, !note.isEmpty {
                Text(note)
                    .font(.footnote)
                    .foregroundColor(GenerateMetricView.Constants.secondaryColor)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
                    .accessibilityIdentifier("generate.auth-required")
            }
        }
        .padding(20)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("generate.job.ready")
    }

    /// Name, then the site it comes from. Sits between the card and Add.
    private func sourceCaption(_ source: BuilderAPI.MetricSource) -> some View {
        let name = source.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let site = sourceSite(source)
        let title = (name?.isEmpty == false) ? name : nil
        return VStack(spacing: 2) {
            if let title {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(GenerateMetricView.Constants.textColor)
            }
            if let site, site.label != title {
                if let url = site.url {
                    Link(site.label, destination: url)
                        .font(.footnote)
                        .foregroundColor(GenerateMetricView.Constants.secondaryColor)
                        .tint(GenerateMetricView.Constants.secondaryColor)
                } else {
                    Text(site.label)
                        .font(.footnote)
                        .foregroundColor(GenerateMetricView.Constants.secondaryColor)
                }
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 280)
        .accessibilityIdentifier("generate.source")
    }

    private func sourceSite(_ source: BuilderAPI.MetricSource) -> (label: String, url: URL?)? {
        let raw = (source.website ?? source.url).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, let url = URL(string: raw) else { return nil }
        let host = url.host?.replacingOccurrences(of: "www.", with: "")
        let label = host.flatMap { $0.isEmpty ? nil : $0 } ?? raw
        return (label, url)
    }

    private var addButton: some View {
        Button {
            onAdd()
        } label: {
            Text(isSaved ? AnyMetricsStrings.Generate.addAgain : AnyMetricsStrings.Metric.add)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(GenerateMetricView.Constants.sendIconColor)
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .background(Capsule().fill(GenerateMetricView.Constants.textColor))
        }
        .buttonStyle(GeneratePressStyle())
        .accessibilityIdentifier("generate.add")
    }
}
