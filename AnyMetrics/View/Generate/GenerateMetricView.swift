import SwiftUI
import VVSI
import AnyMetricsShared

struct GenerateMetricView: View {

    @StateObject
    private var viewState: ViewState<Interactor>
    @ObservedObject
    private var generation: GenerationJobService
    @EnvironmentObject
    private var mainState: ViewState<MainView.Interactor>
    @FocusState
    private var isComposerFocused: Bool
    @State
    private var composerText = ""
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    @Environment(\.colorScheme)
    private var colorScheme
    @Environment(\.presentationMode)
    private var presentationMode
    @State
    private var failedLoad: (jobID: UUID, message: String?)?
    @State
    private var showHistory = false
    @ObservedObject
    private var session = AuthSession.shared
    @State
    private var showTopUp = false
    /// Prompt held while the paywall is open. Sent once a purchase lands.
    @State
    private var promptAwaitingCredits: String?
    @State
    private var purchasedCredits = false
    @State
    private var confirmReset = false
    @State
    private var confirmCancel = false
    private var onDismissResult: () -> Void
    private var onRememberJob: (UUID) -> Void
    /// History passes a job directly. The gallery screen reads `reopen` instead.
    private var suppliedJobID: UUID?
    @ObservedObject
    private var reopen: GenerateReopen
    /// Generate New drops the finished job. The card stays until then.
    @State
    private var dismissedJobID: UUID?
    /// Route already applied on this visit. A restored screen can still be holding an older dialog.
    @State
    private var appliedRouteToken: String?
    /// Metric passed in for Edit with AI. Shown as a chip instead of example tags.
    @State
    private var attachedMetric: Metric?
    @State
    private var confirmHeaders = false
    @State
    private var headersResolved = false
    @State
    private var didTrackScreenOpen = false

    init(
        jobID: UUID? = nil,
        sourceMetric: Metric? = nil,
        reopen: GenerateReopen = .detached,
        generation: GenerationJobService? = nil,
        onDismissResult: @escaping () -> Void = {},
        onRememberJob: @escaping (UUID) -> Void = { _ in }
    ) {
        let generation = generation ?? .shared
        let record = jobID.flatMap { generation.record(jobID: $0) }
        let headersEmpty = sourceMetric?.request?.headers.isEmpty ?? true
        let initialSource: BuilderAPI.MetricInput? = {
            if let sourceMetric, headersEmpty {
                return GeneratedMetricAdapter.metricInput(from: sourceMetric, includeHeaders: false)
            }
            return record?.sourceMetric
        }()
        self.onDismissResult = onDismissResult
        self.onRememberJob = onRememberJob
        self.suppliedJobID = jobID
        _reopen = ObservedObject(wrappedValue: reopen)
        _generation = ObservedObject(wrappedValue: generation)
        _attachedMetric = State(initialValue: sourceMetric)
        _headersResolved = State(initialValue: sourceMetric == nil || headersEmpty)
        _viewState = StateObject(
            wrappedValue: ViewState(Interactor(jobID: jobID, sourceMetric: initialSource, jobs: generation))
        )
    }

    var body: some View {
        let phase = phase
        VStack(spacing: 0) {
            GeometryReader { proxy in
                let size = robotSize(for: proxy.size.height)
                ZStack {
                    if phase == .result, let metric = completedMetric {
                        ScrollView {
                            GeneratedMetricCard(
                                metric: metric,
                                size: size,
                                source: completedSource,
                                isSaved: isSaved(metric),
                                note: authorizationNote,
                                onAdd: { add(metric) }
                            )
                            .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                        }
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.97).combined(with: .opacity))
                    } else {
                        conversation(phase, viewport: proxy.size, robot: size)
                            .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.2), value: phase == .result)
            }
            composerDock(phase)
                .padding(.top, 4)
                .padding(.bottom, 8)
                .frame(maxWidth: 620)
        }
        .background(alignment: .top) {
            RobotGradientWash(
                direction: .down,
                style: robotFaceStyle,
                softness: isDark ? 1 : 0.92,
                opacity: isDark ? Constants.glowOpacityDark : Constants.glowOpacity
            )
            .frame(height: Constants.glowHeight)
            .ignoresSafeArea(edges: [.top, .horizontal])
        }
        .background(Color(uiColor: .systemBackground))
        .navigationTitle(AnyMetricsStrings.Generate.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(isDark ? .dark : .light, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                ZStack {
                    NavigationLink(isActive: $showHistory) {
                        GenerateHistoryView(jobs: generation)
                    } label: {
                        EmptyView()
                    }
                    .opacity(0)

                    Menu {
                        Button {
                            AnalyticsEvents.generateHistoryOpened()
                            showHistory = true
                        } label: {
                            Label(AnyMetricsStrings.Generate.history, systemImage: "clock.arrow.circlepath")
                        }
                        .accessibilityIdentifier("generate.menu.history")

                        if canCancelLiveJob {
                            Button(role: .destructive) {
                                confirmCancel = true
                            } label: {
                                Label(AnyMetricsStrings.Generate.cancel, systemImage: "xmark.circle")
                            }
                            .accessibilityIdentifier("generate.menu.cancel")
                        } else {
                            Button(role: .destructive) {
                                confirmReset = true
                            } label: {
                                Label(AnyMetricsStrings.Generate.reset, systemImage: "arrow.counterclockwise")
                            }
                            .disabled(viewState.state.activity != .idle)
                            .accessibilityIdentifier("generate.menu.reset")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(Constants.textColor)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityIdentifier("generate.menu")
                    .accessibilityLabel(AnyMetricsStrings.Generate.more)
                }
            }
        }
        .alert(AnyMetricsStrings.Generate.reset, isPresented: $confirmReset) {
            Button(AnyMetricsStrings.Generate.reset, role: .destructive) {
                AnalyticsEvents.generateReset(reason: "menu")
                startNew()
            }
            Button(AnyMetricsStrings.Common.close, role: .cancel) {}
        } message: {
            Text(AnyMetricsStrings.Generate.Reset.message)
        }
        .alert(AnyMetricsStrings.Generate.cancel, isPresented: $confirmCancel) {
            Button(AnyMetricsStrings.Generate.cancel, role: .destructive) {
                viewState.trigger(.cancel)
            }
            Button(AnyMetricsStrings.Common.close, role: .cancel) {}
        } message: {
            Text(AnyMetricsStrings.Generate.cancelMessage)
        }
        .alert(AnyMetricsStrings.Generate.SourceHeaders.title, isPresented: $confirmHeaders) {
            Button(AnyMetricsStrings.Generate.SourceHeaders.strip) {
                applySourceMetric(includeHeaders: false)
            }
            Button(AnyMetricsStrings.Generate.SourceHeaders.keep, role: .cancel) {
                applySourceMetric(includeHeaders: true)
            }
        } message: {
            Text(AnyMetricsStrings.Generate.SourceHeaders.message)
        }
        .tint(Constants.textColor)
        .background(DismissNavigationSearch())
        .onAppear {
            if discardedRestoredDialog {
                clearForBlankRoute()
            } else if pinnedFinishedJobID != nil {
                composerText = ""
            }
            appliedRouteToken = reopen.state.token
            if !didTrackScreenOpen {
                didTrackScreenOpen = true
                AnalyticsEvents.generateScreenOpened(entry: generateEntry)
            }
            askAboutHeadersIfNeeded()
        }
        .task {
            guard !isPreview else { return }
            await generation.resume()
            await session.refreshAccount()
        }
        .task(id: detailJobID) {
            if let id = detailJobID { await loadDetails(id) }
        }
        .onChange(of: phase) { next in
            if next != .prompt && next.question?.allowsFreeText != true {
                isComposerFocused = false
            }
        }
        .onChange(of: reopen.state) { next in
            guard reopen !== GenerateReopen.detached else { return }
            appliedRouteToken = next.token
            if let id = next.jobID, dismissedJobID != id, finishedMetric(id) != nil {
                composerText = ""
                return
            }
            if next.jobID == nil, next.token != "new" {
                clearForBlankRoute()
            }
        }
        .onChange(of: viewState.state.jobID) { id in
            if let id {
                onRememberJob(id)
            }
        }
        .onReceive(viewState.notifications) { notification in
            switch notification {
            case .submitted:
                composerText = ""
            case .cancelled:
                clearLocalState()
            case .paymentRequired(let text):
                composerText = text
                askForCredits(text)
            }
        }
        .sheet(isPresented: $showTopUp, onDismiss: finishTopUp) {
            NavigationStack {
                TopUpView(
                    balance: session.account?.balance ?? 0,
                    paid: session.account?.paid ?? false,
                    source: AnalyticsEvents.PaywallSource.generateNoCredits,
                    onPurchased: {
                        purchasedCredits = true
                        showTopUp = false
                    }
                )
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            ImpactHelper.impactButton()
                            showTopUp = false
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundColor(Constants.textColor)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(AnyMetricsStrings.Common.close)
                    }
                }
            }
        }
    }

    /// Last successful `/v1/me`. Zero is stale until that call is repeated; a `balance_topped_up` push refreshes it.
    private var outOfCredits: Bool {
        guard let account = session.account else { return false }
        return account.balance <= 0
    }

    private func askForCredits(_ text: String) {
        isComposerFocused = false
        promptAwaitingCredits = text
        purchasedCredits = false
        showTopUp = true
    }

    private func finishTopUp() {
        let text = promptAwaitingCredits
        promptAwaitingCredits = nil
        guard purchasedCredits, let text, phase == .prompt else { return }
        purchasedCredits = false
        submitPrompt(text)
    }

    private var isDark: Bool { colorScheme == .dark }

    private var record: GenerationJobRecord? {
        activeJobID.flatMap { generation.record(jobID: $0) }
    }

    private var phase: Phase {
        viewState.state.phase(
            for: record,
            hasMetric: completedMetric != nil,
            loadingFailed: failedLoad != nil && failedLoad?.jobID == activeJobID,
            reconnecting: activeJobID.map(generation.isReconnecting) ?? false
        )
    }

    private var detailJobID: UUID? {
        guard record == nil || record?.needsDetails == true else { return nil }
        return activeJobID
    }

    private func loadDetails(_ id: UUID) async {
        failedLoad = nil
        do {
            try await generation.loadDetails(jobID: id)
        } catch {
            guard !Task.isCancelled, id == activeJobID else { return }
            failedLoad = (id, id == suppliedJobID ? Self.historyNotFoundMessage(for: error) : nil)
        }
    }

    static func historyNotFoundMessage(for error: Error) -> String? {
        guard let clientError = error as? BuilderAPI.ClientError,
              case .status(404, let failure?) = clientError else { return nil }
        let message = failure.message.trimmingCharacters(in: .whitespacesAndNewlines)
        return message.isEmpty ? nil : message
    }

    private var canCancelLiveJob: Bool {
        record?.isOpen == true && viewState.state.activity == .idle
    }

    private func submitPrompt(_ text: String, answering jobID: UUID? = nil) {
        guard headersResolved, viewState.state.activity == .idle else { return }
        isComposerFocused = false
        viewState.trigger(.send(text, answering: jobID))
    }

    private func composerDock(_ phase: Phase) -> some View {
        VStack(spacing: 8) {
            switch phase {
            case .prompt:
                if let title = attachedMetric?.title ?? viewState.state.sourceMetric?.title {
                    GenerateSourceMetricChip(title: title)
                } else {
                    GenerateExamples(examples: viewState.state.examples) { example in
                        AnalyticsEvents.generateExampleSelected(exampleID: example.id)
                        composerText = example.title
                        isComposerFocused = true
                    }
                }
                composer(answering: nil)
            case .question(let question):
                if question.allowsFreeText, let id = activeJobID {
                    composer(answering: id)
                } else {
                    statusText(viewState.state.generationError ?? AnyMetricsStrings.Generate.chooseOption)
                        .padding(.vertical, 12)
                }
            case .waiting:
                if let error = viewState.state.generationError { statusText(error) }
                if canCancelLiveJob {
                    GenerateDockButton(title: AnyMetricsStrings.Generate.cancel, identifier: "generate.cancel") {
                        confirmCancel = true
                    }
                } else {
                    Color.clear.frame(height: 48)
                }
            case .retrySubmission:
                GenerateDockButton(title: AnyMetricsStrings.Generate.tryAgain, identifier: "generate.retry") {
                    guard let text = viewState.state.userLines.first else { return }
                    AnalyticsEvents.generateRetry()
                    submitPrompt(text)
                }
            case .edit:
                GenerateDockButton(title: AnyMetricsStrings.Generate.editPrompt, identifier: "generate.retry") {
                    AnalyticsEvents.generateRetry()
                    startNew(editing: record?.prompt)
                }
            case .reload:
                GenerateDockButton(title: AnyMetricsStrings.Generate.tryAgain, identifier: "generate.retry") {
                    guard let id = activeJobID else { return }
                    Task { await loadDetails(id) }
                }
            case .result:
                GenerateDockButton(title: AnyMetricsStrings.Generate.generateNew, identifier: "generate.new") {
                    AnalyticsEvents.generateReset(reason: "new")
                    startNew()
                }
            }
        }
    }

    @ViewBuilder
    private func composer(answering jobID: UUID?) -> some View {
        let text = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count > GenerationJobService.maximumPromptLength {
            statusText(AnyMetricsStrings.Generate.promptTooLong)
        } else if let error = viewState.state.generationError {
            statusText(error)
        } else if jobID == nil, outOfCredits {
            statusText(AnyMetricsStrings.Generate.noCredits)
        }
        GenerateComposer(
            text: $composerText,
            isFocused: $isComposerFocused,
            placeholder: jobID == nil ? AnyMetricsStrings.Generate.placeholder : AnyMetricsStrings.Generate.answerPlaceholder,
            fieldIdentifier: jobID == nil ? "generate.draft" : "generate.answer"
        ) {
            let prompt = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !prompt.isEmpty else { return }
            ImpactHelper.impactButton()
            submitPrompt(prompt, answering: jobID)
        }
        .disabled(!headersResolved)
        .onChange(of: composerText) { _ in
            if viewState.state.generationError != nil { viewState.trigger(.clearError) }
        }
    }

    /// Blank route after a finished visit, while this screen still has the previous dialog.
    private var discardedRestoredDialog: Bool {
        guard reopen !== GenerateReopen.detached else { return false }
        guard reopen.state.jobID == nil, reopen.state.token != "new" else { return false }
        guard appliedRouteToken != reopen.state.token else { return false }
        return viewState.state.jobID != nil || !viewState.state.userLines.isEmpty
    }

    /// The gallery reopens an in-progress job through `reopen`. A restored conversation does not replace it.
    private var requestedJobID: UUID? {
        reopen === GenerateReopen.detached ? suppliedJobID : reopen.state.jobID
    }

    private func finishedMetric(_ jobID: UUID) -> Metric? {
        generation.record(jobID: jobID)?.job.flatMap(GeneratedMetricAdapter.metric(from:))
    }

    private func clearForBlankRoute() {
        dismissedJobID = nil
        composerText = ""
        isComposerFocused = false
        clearAttachedMetric()
        viewState.trigger(.reset(keepingSource: false))
    }

    private func clearLocalState() {
        dismissedJobID = requestedJobID
        isComposerFocused = false
        composerText = ""
        clearAttachedMetric()
        onDismissResult()
    }

    private func startNew(editing prompt: String? = nil) {
        if let prompt {
            dismissedJobID = requestedJobID
            composerText = prompt
            onDismissResult()
        } else {
            clearLocalState()
        }
        viewState.trigger(.reset(keepingSource: prompt != nil))
    }

    private func clearAttachedMetric() {
        attachedMetric = nil
        confirmHeaders = false
        headersResolved = true
    }

    private func askAboutHeadersIfNeeded() {
        guard !headersResolved, let metric = attachedMetric else { return }
        let headers = metric.request?.headers ?? [:]
        if headers.isEmpty {
            applySourceMetric(includeHeaders: false)
            return
        }
        confirmHeaders = true
    }

    private func applySourceMetric(includeHeaders: Bool) {
        guard let metric = attachedMetric else {
            headersResolved = true
            return
        }
        viewState.trigger(
            .setSourceMetric(
                GeneratedMetricAdapter.metricInput(from: metric, includeHeaders: includeHeaders)
            )
        )
        headersResolved = true
    }

    /// Finished job passed in from the gallery. Wins over a conversation restored from the previous visit.
    private var pinnedFinishedJobID: UUID? {
        guard let requestedJobID, dismissedJobID != requestedJobID else { return nil }
        guard finishedMetric(requestedJobID) != nil else { return nil }
        return requestedJobID
    }

    private var activeJobID: UUID? {
        pinnedFinishedJobID ?? viewState.state.jobID
    }

    private var completedMetric: Metric? {
        guard let jobID = activeJobID,
              let job = generation.record(jobID: jobID)?.job,
              var metric = GeneratedMetricAdapter.metric(from: job) else { return nil }
        metric.widgetAppearance = StarterMetric.appearance(for: .haze)
        metric.widgetDesign = .roundedCard
        return metric
    }

    /// Draft is ready, but the source still needs a key or an account.
    private var authorizationNote: String? {
        guard let jobID = activeJobID,
              let job = generation.record(jobID: jobID)?.job,
              GeneratedMetricAdapter.needsAuthorization(job) else { return nil }
        return AnyMetricsStrings.Generate.authRequired
    }

    private var completedSource: BuilderAPI.MetricSource? {
        guard let jobID = activeJobID,
              let source = generation.record(jobID: jobID)?.job?.result?.source else { return nil }
        return source
    }

    private func isSaved(_ metric: Metric) -> Bool {
        mainState.state.metrics[metric.id] != nil && mainState.state.personalMetrics[metric.id] != nil
    }

    private var generateEntry: String {
        if attachedMetric != nil {
            return AnalyticsEvents.GenerateEntry.editWithAI
        }
        if suppliedJobID != nil {
            return AnalyticsEvents.GenerateEntry.history
        }
        return AnalyticsEvents.GenerateEntry.gallery
    }

    private func add(_ metric: Metric) {
        // Already on the dashboard: add a fresh copy instead of blocking the button.
        let toAdd = isSaved(metric) ? metric.duplicated() : metric
        ImpactHelper.success()
        let isEdit = attachedMetric != nil
            || activeJobID.flatMap { generation.record(jobID: $0)?.sourceMetric } != nil
        AnalyticsEvents.metricAdded(
            source: AnalyticsEvents.Source.generate,
            type: toAdd.type,
            resultKind: toAdd.resultKind,
            isEdit: isEdit
        )
        mainState.trigger(.addPersonalMetricAndRefresh(toAdd))
        presentationMode.wrappedValue.dismiss()
    }

    /// Smaller on short screens and while the keyboard is up, so the bubble, examples and field all fit.
    private func robotSize(for height: CGFloat) -> CGFloat {
        min(Constants.robotMaxSize, max(Constants.robotMinSize, height * Constants.robotHeightShare)).rounded()
    }

    private func conversation(_ phase: Phase, viewport: CGSize, robot: CGFloat) -> some View {
        let width = Constants.textWidth(in: viewport.width)
        let lines = viewState.state.lines(for: record)
        let kind = faceKind(phase)
        return ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 0) {
                    RobotFaceView(size: robot, kind: kind, style: robotFaceStyle, loop: phase.isWorking)
                        .frame(width: robot, height: robot)

                    RobotLineBubble(
                        text: message(phase),
                        options: phase.question?.options.filter {
                            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        } ?? [],
                        optionPreviews: phase.question?.optionPreviews ?? [],
                        refundedCredits: record?.refundedCredits,
                        isWorking: phase.isWorking,
                        maxWidth: width,
                        onSelectOption: { option in
                            guard let id = activeJobID, self.phase.question == phase.question else { return }
                            ImpactHelper.impactButton()
                            submitPrompt(option, answering: id)
                        }
                    )
                    .padding(.top, -robot * Constants.bubbleOverlapShare)
                    if !lines.isEmpty {
                        Spacer(minLength: 32)
                        GenerateMessageLane(lines: lines, maxWidth: width)
                    }
                }
                .padding(.top, min(32, max(12, viewport.height * 0.075)))
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, minHeight: viewport.height, alignment: .top)
                .contentShape(Rectangle())
                .id("conversation")
                .onTapGesture { isComposerFocused = false }
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: phase) { next in
                if !next.isWorking || viewState.state.activity == .submitting {
                    reader.scrollTo("conversation", anchor: .top)
                }
            }
        }
    }

    private var robotFaceStyle: RobotFaceView.Style {
        session.account?.subscription.pro == true ? .premium : .standard
    }

    private func faceKind(_ phase: Phase) -> RobotFaceView.Kind {
        switch phase {
        case .prompt, .result: return .glance
        case .waiting: return .working
        case .question: return .awaiting
        case .edit, .retrySubmission, .reload: return .notFound
        }
    }

    private func message(_ phase: Phase) -> String {
        switch phase {
        case .prompt:
            return viewState.state.sourceMetric == nil && attachedMetric == nil
                ? AnyMetricsStrings.Generate.greeting : AnyMetricsStrings.Generate.editGreeting
        case .waiting(let text), .edit(let text), .retrySubmission(let text): return text
        case .question(let question): return question.text
        case .reload:
            if let failedLoad, failedLoad.jobID == activeJobID, let message = failedLoad.message {
                return message
            }
            return AnyMetricsStrings.Generate.loadFailed
        case .result: return ""
        }
    }

    private func statusText(_ text: String) -> some View {
        Text(text)
            .font(Constants.examplesFont)
            .foregroundColor(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
    }
}

#if DEBUG
struct GenerateMetricView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationView {
            GenerateMetricView()
        }
        .environmentObject(ViewState(MainView.Interactor()))
        .preferredColorScheme(.light)
    }
}
#endif
