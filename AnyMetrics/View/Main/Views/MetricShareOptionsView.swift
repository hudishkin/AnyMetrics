import SwiftUI
import AnyMetricsShared

struct MetricShareOptionsView: View {

    private enum Constants {
        static let contentSpacing: CGFloat = 8
        static let sectionSpacing: CGFloat = 24
        static let buttonCorner: CGFloat = 30
        static let cardCorner: CGFloat = 18
        static let previewWidth: CGFloat = 220
        static let horizontalPadding: CGFloat = 24
        static let topPadding: CGFloat = 28
        static let bottomPadding: CGFloat = 36
        static let textColor = AnyMetricsAsset.Assets.baseText.swiftUIColor
        static let secondaryColor = AnyMetricsAsset.Assets.secondaryText.swiftUIColor
        static let buttonBackground = AnyMetricsAsset.Assets.galleryItemBackground.swiftUIColor
        static let fontTitle = Font.system(size: 28, weight: .bold, design: .default)
        static let fontSubtitle = Font.system(size: 16, weight: .regular, design: .default)
        static let fontButton = Font.system(size: 17, weight: .semibold, design: .default)
        static let fontRow = Font.system(size: 17, weight: .medium, design: .default)
        static let fontSecondary = Font.system(size: 16, weight: .medium, design: .default)
        static let closeSize: CGFloat = 30
    }

    let metric: Metric
    var onShared: (MetricSharePayload, Bool) -> Void
    var onCancel: (() -> Void)?

    @State
    private var qrImage: UIImage?
    @State
    private var shareKind: MetricShareKind = .image
    @State
    private var includeHeaders = false
    @State
    private var isSharing = false
    @State
    private var showShareInfo = false
    @State
    private var errorMessage: String?
    @State
    private var didCopyCurl = false
    @Environment(\.dismiss)
    private var dismiss

    private var canShare: Bool {
        !isSharing && (shareKind == .image || metric.request != nil)
    }

    private var curlCommand: String? {
        guard let request = metric.request else { return nil }
        return MetricShareComposer.curlCommand(for: request, includeHeaders: includeHeaders)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Constants.sectionSpacing) {
                    header
                    if metric.request != nil {
                        kindPicker
                    }
                    if shareKind != .curl {
                        cardPreview
                    }
                    modeDetails
                }
                .padding(.horizontal, Constants.horizontalPadding)
                .padding(.top, Constants.topPadding)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            .scrollIndicators(.hidden)

            if shareKind != .image, metric.request != nil {
                VStack(alignment: .leading, spacing: 12) {
                    Divider()
                    headersToggle
                    MetricRequestNotice(
                        includesRequest: includeHeaders,
                        showsBackground: false,
                        warningText: AnyMetricsStrings.Metric.Share.headersWarning,
                        safeText: AnyMetricsStrings.Metric.Share.headersSafe
                    )
                }
                .padding(.horizontal, Constants.horizontalPadding)
                .padding(.bottom, 8)
            }
            shareButton
                .padding(.horizontal, Constants.horizontalPadding)
                .padding(.top, 8)
                .padding(.bottom, Constants.bottomPadding)
                .frame(maxWidth: .infinity)
                .background(Color(uiColor: .systemBackground))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("metric.share.root")
        .background(Color(uiColor: .systemBackground))
        .animation(nil, value: shareKind)
        .onChange(of: shareKind) { _ in didCopyCurl = false }
        .onChange(of: includeHeaders) { _ in didCopyCurl = false }
        .modifier(ShareFittedSheetModifier())
        .task {
            if qrImage == nil {
                qrImage = MetricShareComposer.qrImage(
                    url: MetricShareComposer.appStoreURL,
                    size: MetricShareComposer.qrSide * 2
                )
            }
        }
        .alert(AnyMetricsStrings.Common.error, isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button(AnyMetricsStrings.Common.ok, role: .cancel) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: Constants.contentSpacing) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(AnyMetricsStrings.Metric.Share.title)
                        .font(Constants.fontTitle)
                        .foregroundColor(Constants.textColor)

                    Button {
                        showShareInfo = true
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(Constants.secondaryColor)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(infoText)
                    .disabled(isSharing)
                }

                Text(metric.title)
                    .font(Constants.fontSubtitle)
                    .foregroundColor(Constants.secondaryColor)
                    .lineLimit(2)
            }

            Spacer(minLength: 12)

            Button {
                onCancel?()
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: Constants.closeSize))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Constants.secondaryColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AnyMetricsStrings.Common.close)
            .disabled(isSharing)
        }
        .popover(isPresented: $showShareInfo) {
            Text(infoText)
                .font(Constants.fontSecondary)
                .foregroundColor(Constants.textColor)
                .fixedSize(horizontal: false, vertical: true)
                .padding(16)
                .frame(width: 280)
                .modifier(ShareInfoPopoverAdaptation())
        }
    }

    private var cardPreview: some View {
        let width = shareKind == .file ? 180.0 : Constants.previewWidth
        return MetricShareCardView(metric: metric, qrImage: qrImage)
            .environment(\.colorScheme, .light)
            .frame(width: MetricShareComposer.cardSize.width, height: MetricShareComposer.cardSize.height)
            .scaleEffect(width / MetricShareComposer.cardSize.width)
            .frame(
                width: width,
                height: width * MetricShareComposer.cardSize.height / MetricShareComposer.cardSize.width
            )
            .clipShape(RoundedRectangle(cornerRadius: Constants.cardCorner, style: .continuous))
            .shadow(color: Color.black.opacity(0.18), radius: 16, y: 8)
            .frame(maxWidth: .infinity)
            .compositingGroup()
            .transaction { $0.animation = nil }
            .accessibilityHidden(true)
    }

    private var curlPreview: some View {
        Group {
            if let curlCommand {
                Text(curlCommand)
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .foregroundColor(Constants.textColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            } else {
                Text(AnyMetricsStrings.Metric.Share.curlMissing)
                    .font(Constants.fontSecondary)
                    .foregroundColor(Constants.secondaryColor)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Constants.buttonBackground)
        .cornerRadius(Constants.cardCorner)
    }

    private var modeDetails: some View {
        VStack(alignment: .leading, spacing: Constants.sectionSpacing) {
            Text(infoText)
                .font(Constants.fontSecondary)
                .foregroundColor(Constants.secondaryColor)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            if shareKind == .curl {
                curlPreview
            }
        }
    }

    private var infoText: String {
        switch shareKind {
        case .file:
            return AnyMetricsStrings.Metric.Share.subtitle
        case .image:
            return AnyMetricsStrings.Metric.Share.imageOnlySubtitle
        case .curl:
            return AnyMetricsStrings.Metric.Share.curlSubtitle
        }
    }

    private var kindPicker: some View {
        VStack(alignment: .leading, spacing: Constants.contentSpacing) {
            Text(AnyMetricsStrings.Metric.Share.kind)
                .font(Constants.fontRow)
                .foregroundColor(Constants.textColor)

            Picker(AnyMetricsStrings.Metric.Share.kind, selection: $shareKind) {
                Text(AnyMetricsStrings.Metric.Share.kindImage).tag(MetricShareKind.image)
                Text(AnyMetricsStrings.Metric.Share.kindFile).tag(MetricShareKind.file)
                Text(AnyMetricsStrings.Metric.Share.kindCurl).tag(MetricShareKind.curl)
            }
            .pickerStyle(.segmented)
            .disabled(isSharing)
            .accessibilityIdentifier("metricShare.kind")
        }
    }

    private var headersToggle: some View {
        Toggle(isOn: $includeHeaders) {
            Text(AnyMetricsStrings.Metric.Share.includeHeaders)
                .font(Constants.fontRow)
                .foregroundColor(Constants.textColor)
        }
        .disabled(isSharing)
        .accessibilityIdentifier("metricShare.includeHeaders")
    }

    private var primaryButtonTitle: String {
        guard shareKind == .curl else { return AnyMetricsStrings.Metric.Share.button }
        return didCopyCurl
            ? AnyMetricsStrings.Metric.Share.curlCopied
            : AnyMetricsStrings.Metric.Share.copyCurl
    }

    private var shareButton: some View {
        Button {
            ImpactHelper.impactButton()
            if shareKind == .curl {
                copyCurl()
            } else {
                share()
            }
        } label: {
            Group {
                if isSharing {
                    ProgressView()
                } else {
                    Text(primaryButtonTitle)
                        .font(Constants.fontButton)
                        .foregroundColor(Constants.textColor)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        }
        .background(Constants.buttonBackground)
        .cornerRadius(Constants.buttonCorner)
        .disabled(!canShare)
        .opacity(canShare ? 1 : 0.4)
        .accessibilityIdentifier(shareKind == .curl ? "metricShare.copyCurlButton" : "metricShare.share")
    }

    private func copyCurl() {
        guard let curlCommand else { return }
        UIPasteboard.general.string = curlCommand
        ImpactHelper.success()
        didCopyCurl = true
    }

    private func share() {
        guard canShare else { return }
        isSharing = true
        let metricToShare = metric
        let kind = shareKind
        let options = MetricExportOptions(
            includeRequest: kind == .file,
            includeWidgetStyle: true,
            includeHeaders: includeHeaders
        )

        Task { @MainActor in
            do {
                let payload = try MetricShareComposer.writePayload(
                    metric: metricToShare,
                    options: options,
                    kind: kind
                )
                isSharing = false
                onShared(payload, includeHeaders)
            } catch {
                isSharing = false
                errorMessage = Self.message(for: error)
            }
        }
    }

    private static func message(for error: Error) -> String {
        if let shareError = error as? MetricShareWriteError, case .missingRequest = shareError {
            return AnyMetricsStrings.Metric.Share.curlMissing
        }
        if let storeError = error as? WidgetBackgroundStoreError {
            switch storeError {
            case .imageUnavailableForExport:
                return AnyMetricsStrings.Metric.Export.imageUnavailable
            case .containerUnavailable, .encodingFailed, .invalidBase64, .invalidURL, .downloadFailed:
                break
            }
        }
        return AnyMetricsStrings.Metric.Share.failed
    }
}

private struct ShareInfoPopoverAdaptation: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.4, *) {
            content.presentationCompactAdaptation(.popover)
        } else {
            content
        }
    }
}

private struct ShareFittedSheetModifier: ViewModifier {
    func body(content: Content) -> some View {
        let fitted = content
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        if #available(iOS 16.4, *) {
            fitted.presentationBackground(Color(uiColor: .systemBackground))
        } else {
            fitted
        }
    }
}

#if DEBUG
#Preview {
    MetricShareOptionsView(metric: Mocks.metricJson, onShared: { _, _ in })
        .preferredColorScheme(.dark)
}
#endif
