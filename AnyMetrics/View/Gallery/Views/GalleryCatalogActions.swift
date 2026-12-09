import SwiftUI
import AnyMetricsShared

extension GalleryView {

    struct CatalogActions: View {
        @Binding var showGenerate: Bool
        @Binding var showAddMenu: Bool
        @Binding var showImportMenu: Bool
        @Binding var allowDismissed: Bool

        var generateJobID: UUID?
        var generateRoute: String
        var generateReopen: GenerateReopen
        var freeAttempts: String?
        var formSession: MetricFormSession

        var onGenerate: () -> Void
        var onDismissResult: () -> Void
        var onRememberJob: (UUID) -> Void
        var onAddCustom: (Metric) -> Void
        var onImported: (Metric) -> Void

        var body: some View {
            generateRow
            manualRow
            importRow
        }

        private var generateRow: some View {
            ZStack {
                NavigationLink(isActive: $showGenerate) {
                    GenerateMetricView(
                        jobID: generateJobID,
                        reopen: generateReopen,
                        onDismissResult: onDismissResult,
                        onRememberJob: onRememberJob
                    )
                    .id(generateRoute)
                } label: {
                    EmptyView()
                }
                .opacity(0)

                Button(action: onGenerate) {
                    HStack(spacing: 12) {
                        GenerateAIAnimation()
                        Text(AnyMetricsStrings.Metric.Add.generateAi)
                            .font(Constants.itemTitleFont)
                        Spacer(minLength: 8)
                        if let freeAttempts {
                            Text(freeAttempts)
                                .font(TopUpView.Constants.fontBadge)
                                .lineLimit(1)
                                .foregroundColor(TopUpView.Constants.badgeInk)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    LinearGradient(
                                        gradient: TopUpView.Constants.accent,
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .clipShape(Capsule())
                                .layoutPriority(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
            }
            .accessibilityIdentifier("catalog.generateByAI")
            .tint(AnyMetricsAsset.Assets.baseText.swiftUIColor)
            .listRowSeparator(.hidden)
            .modifier(GenerateAIBorder())
        }

        private var manualRow: some View {
            NavigationLink(isActive: $showAddMenu) {
                MetricFormView(
                    allowDismissed: $allowDismissed,
                    formSession: formSession,
                    action: onAddCustom
                )
                .navigationTitle(AnyMetricsStrings.Addmetric.titleNew)
                .navigationBarTitleDisplayMode(.inline)
            } label: {
                actionLabel(
                    icon: Image(systemName: "plus"),
                    title: AnyMetricsStrings.Metric.Add.manual
                )
            }
            .buttonStyle(PlainButtonStyle())
            .accessibilityIdentifier("catalog.manual")
            .galleryActionRow()
        }

        private var importRow: some View {
            NavigationLink(isActive: $showImportMenu) {
                ImportMetricView(onImported: onImported)
                    .navigationTitle(AnyMetricsStrings.Import.title)
                    .navigationBarTitleDisplayMode(.inline)
            } label: {
                actionLabel(
                    icon: Image(systemName: "square.and.arrow.down"),
                    title: AnyMetricsStrings.Metric.Add.importRow
                )
            }
            .buttonStyle(PlainButtonStyle())
            .accessibilityIdentifier("catalog.import")
            .galleryActionRow()
        }

        private func actionLabel(icon: Image, title: String) -> some View {
            HStack(spacing: 12) {
                icon
                    .font(.system(size: Constants.createNewIcon, weight: .thin))
                    .frame(width: Constants.createNewIcon, height: Constants.createNewIcon)
                Text(title).font(Constants.itemTitleFont)
            }
        }
    }
}

private struct GenerateAIAnimation: View {
    private static let freeInk = Color(white: 0.17083333)

    @ObservedObject
    private var session = AuthSession.shared

    private var isPro: Bool {
        session.account?.subscription.pro == true
    }

    var body: some View {
        RobotFaceView(
            size: 16,
            kind: .widget,
            style: isPro ? .premium : .standard,
            ink: isPro ? .white : Self.freeInk
        )
        .frame(width: 16, height: 28)
    }
}

private struct GenerateAIBorder: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.bottom, 16)
            .listRowBackground(plate)
    }

    private var plate: some View {
        AIGradientBorder(cornerRadius: GalleryView.Constants.itemCorner)
            .padding(.horizontal, 4)
            .padding(.top, 2)
            .padding(.bottom, 16)
    }
}
