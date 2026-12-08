import SwiftUI
import VVSI
import AnyMetricsShared

struct GenerateMetricView: View {

    @StateObject
    private var viewState: ViewState<Interactor>
    @ObservedObject
    private var generation = GenerationJobService.shared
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
    /// Hidden bubble is pre-rotated, so the next compose entrance can tumble it in.
    @State
    private var bubbleTucked: Bool
    /// Bumps when a tuck should be dropped. A late tuck must not flip a visible bubble.
    @State
    private var tuckToken = 0
    @State
    private var questionEcho: String?
    @State
    private var shownLine = ""
    @State
    private var lineHidden = false
    @State
    private var lineSqueezed = false
    @State
    private var robotLineToken = 0
    @State
    private var preparingNew = false
    @State
    private var sending = false
    /// Shown before the async send lands. The field animation used to drop that update.
    @State
    private var pendingLines: [String] = []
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
    /// Closes an open message menu when the rest of the screen is tapped.
    @State
    private var messageMenuDismiss = 0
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
        onDismissResult: @escaping () -> Void = {},
        onRememberJob: @escaping (UUID) -> Void = { _ in }
    ) {
        let record = jobID.flatMap { GenerationJobService.shared.record(jobID: $0) }
        let done = record?.job.flatMap(GeneratedMetricAdapter.metric(from:)) != nil
        let answers = record?.job?.dialog.compactMap(\.answer) ?? []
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
        _bubbleTucked = State(initialValue: done)
        _attachedMetric = State(initialValue: sourceMetric)
        _headersResolved = State(initialValue: sourceMetric == nil || headersEmpty)
        _viewState = StateObject(
            wrappedValue: ViewState(
                Interactor(
                    jobID: jobID,
                    prompt: record?.prompt,
                    answers: answers,
                    sourceMetric: initialSource
                )
            )
        )
    }

    var body: some View {
        GeometryReader { proxy in
            let robot = robotSize(for: proxy.size.height)
            ZStack(alignment: .top) {
                ZStack {
                    if let metric = completedMetric, presentsResult {
                        GeneratedMetricCard(
                            metric: metric,
                            size: robot,
                            source: completedSource,
                            isSaved: isSaved(metric),
                            note: authorizationNote,
                            onAdd: { add(metric) }
                        )
                        .transition(.scale(scale: 0.94).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(presentsResult)
                .animation(cardMotion, value: presentsResult)

                VStack(spacing: 0) {
                    robotHeader(width: proxy.size.width, robot: robot)
                    GenerateMessageLane(
                        lines: indexedLines,
                        scrollKey: presentsResult ? [] : displayedUserLines,
                        speech: speech,
                        dismissToken: messageMenuDismiss
                    )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .opacity(presentsResult ? 0 : 1)
                        .allowsHitTesting(!presentsResult)
                        .accessibilityHidden(presentsResult)
                        .animation(reduceMotion ? .easeOut(duration: 0.2) : .easeOut(duration: 0.22), value: presentsResult)
                }
                .allowsHitTesting(!presentsResult)
            }
            .padding(.bottom, Constants.composerSlot)
            .contentShape(Rectangle())
            .onTapGesture {
                isComposerFocused = false
                messageMenuDismiss += 1
            }
        }
        .overlay(alignment: .bottom) {
            composerDock
        }
        .animation(.spring(response: 0.48, dampingFraction: 0.84), value: showsAnswerComposer)
        .animation(.spring(response: 0.48, dampingFraction: 0.84), value: showsRetry)
        .background(alignment: .top) {
            RobotGradientWash(
                direction: .down,
                style: robotFaceStyle,
                softness: isDark ? 1 : 0.92,
                opacity: isDark ? Constants.glowOpacityDark : Constants.glowOpacity
            )
            .frame(height: Constants.glowHeight)
            .ignoresSafeArea(edges: .top)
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
                        GenerateHistoryView()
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
                        }

                        Button(role: .destructive) {
                            confirmReset = true
                        } label: {
                            Label(AnyMetricsStrings.Generate.reset, systemImage: "arrow.counterclockwise")
                        }
                        .accessibilityIdentifier("generate.menu.reset")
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
                cancelLive()
            }
            Button(AnyMetricsStrings.Common.close, role: .cancel) {}
        } message: {
            Text(AnyMetricsStrings.Generate.Reset.message)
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
                clearFinishedChrome()
            }
            appliedRouteToken = reopen.state.token
            viewState.trigger(.onAppear)
            if !didTrackScreenOpen {
                didTrackScreenOpen = true
                AnalyticsEvents.generateScreenOpened(entry: generateEntry)
            }
            Task { await session.refreshAccount() }
            if shownLine.isEmpty {
                shownLine = robotLine
            }
            if let question = liveQuestion {
                questionEcho = question.text
            }
            askAboutHeadersIfNeeded()
        }
        .onChange(of: presentsResult) { showing in
            guard showing else { return }
            isComposerFocused = false
            scheduleBubbleCock()
        }
        .onChange(of: robotLine) { newValue in
            updateRobotLine(newValue)
        }
        .onChange(of: liveQuestion) { question in
            if let question {
                questionEcho = question.text
            } else if completedMetric == nil {
                questionEcho = nil
            }
        }
        .onChange(of: viewState.state.draft) { newValue in
            guard !sending, composerText != newValue else { return }
            composerText = newValue
        }
        .onChange(of: reopen.state) { next in
            guard reopen !== GenerateReopen.detached else { return }
            appliedRouteToken = next.token
            if let id = next.jobID, dismissedJobID != id, finishedMetric(id) != nil {
                clearFinishedChrome()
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
            clearPreparingNewIfReady()
        }
        .onChange(of: viewState.state.userLines) { lines in
            if lines.isEmpty || lines.count >= pendingLines.count {
                pendingLines = []
            }
            clearPreparingNewIfReady()
        }
        .onChange(of: showsWaitingComposer) { waiting in
            if waiting {
                isComposerFocused = false
            } else {
                sending = false
            }
        }
        .onChange(of: locksAnswerComposer) { locked in
            if locked {
                isComposerFocused = false
            }
        }
        .onReceive(viewState.notifications) { notification in
            switch notification {
            case .submitted:
                isComposerFocused = false
            case .paymentRequired(let text):
                sending = false
                pendingLines = []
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

    /// Last successful `/v1/me`. Zero is stale until that call is repeated: an admin credit does not push itself to the app.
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
        guard purchasedCredits, let text, showsPromptComposer else { return }
        purchasedCredits = false
        submitPrompt(text)
    }

    private func submitPrompt(_ text: String) {
        sending = true
        pendingLines.append(text)
        composerText = ""
        isComposerFocused = false
        viewState.trigger(.send(text))
    }

    private var isDark: Bool { colorScheme == .dark }

    /// Face, bubble, and field. Off while the finished metric holds the screen.
    private var composeShown: Bool { !presentsResult }

    private var composerDock: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 10) {
                if composeShown, !showsRetry, let error = viewState.state.generationError {
                    statusText(error)
                } else if showsPromptComposer, outOfCredits {
                    statusText(AnyMetricsStrings.Generate.noCredits)
                }
                if showsPromptComposer {
                    if let attachedMetric {
                        GenerateSourceMetricChip(title: attachedMetric.title)
                    } else {
                        GenerateExamples(examples: viewState.state.examples) { example in
                            composerText = example.title
                            viewState.trigger(.selectExample(example.id))
                            DispatchQueue.main.async {
                                isComposerFocused = true
                            }
                        }
                    }
                }
                if showsRetry {
                    retryButton
                } else {
                    composer(
                        answer: showsAnswerComposer,
                        waiting: fieldWaiting,
                        locked: locksAnswerComposer
                    )
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 8)
            .offset(y: composeShown || reduceMotion ? 0 : 76)
            .opacity(composeShown ? 1 : 0)
            .allowsHitTesting(composeShown)
            .accessibilityHidden(!composeShown)
            .animation(fieldMotion, value: composeShown)

            Group {
                if showsNew {
                    newButton
                        .padding(.top, 4)
                        .padding(.bottom, 8)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: showsNew)
        }
    }

    private var showsPromptComposer: Bool {
        preparingNew || (completedMetric == nil && displayedUserLines.isEmpty)
    }

    private var showsNew: Bool {
        presentsResult
    }

    /// The card stays up once it exists. Generate New is what takes it down.
    private var presentsResult: Bool {
        !preparingNew && completedMetric != nil
    }

    private var showsAnswerComposer: Bool {
        completedMetric == nil && liveQuestion != nil && !viewState.state.isAnswering
    }

    /// Choice-only questions keep the field visible, but typing and Send stay off.
    private var locksAnswerComposer: Bool {
        showsAnswerComposer && !(liveQuestion?.allowsFreeText ?? true)
    }

    /// Covers the gap before the job state catches the tap.
    private var fieldWaiting: Bool {
        showsWaitingComposer || sending
    }

    /// The field stays up while a search or an answer is in flight.
    private var showsWaitingComposer: Bool {
        completedMetric == nil
            && !preparingNew
            && !showsRetry
            && !isCancelled
            && (viewState.state.isAnswering || (!displayedUserLines.isEmpty && liveQuestion == nil))
    }

    private var faceKind: RobotFaceView.Kind {
        if showsAnswerComposer {
            return .awaiting
        }
        if completedMetric == nil, failureMessage != nil || isCancelled {
            return .notFound
        }
        if completedMetric == nil, isSearching {
            return .working
        }
        return .glance
    }

    /// Prompt sent, answer in flight, or the job is still finding a source.
    private var isSearching: Bool {
        sending || viewState.state.isAnswering || showsWaitingComposer || showsResearching || !displayedUserLines.isEmpty
    }

    /// Greeting plays once. The other scenes play their intro once, then keep a quiet loop going.
    private var faceLoops: Bool {
        switch faceKind {
        case .working, .awaiting, .notFound:
            true
        case .glance, .widget:
            false
        }
    }

    private var showsRetry: Bool {
        !preparingNew
            && completedMetric == nil
            && liveQuestion == nil
            && !viewState.state.isAnswering
            && (failureMessage != nil || isCancelled)
    }

    /// Open job that can still be stopped on the server.
    private var canCancelLiveJob: Bool {
        guard !presentsResult, let jobID = viewState.state.jobID,
              let record = generation.record(jobID: jobID) else { return false }
        return record.isOpen
    }

    private var isCancelled: Bool {
        guard completedMetric == nil, let jobID = activeJobID,
              let record = generation.record(jobID: jobID) else { return false }
        return record.status == .cancelled || record.job?.status == .cancelled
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

    private func clearFinishedChrome() {
        preparingNew = false
        sending = false
        pendingLines = []
        composerText = ""
        questionEcho = nil
    }

    private func clearForBlankRoute() {
        tuckToken += 1
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            dismissedJobID = nil
            preparingNew = false
            sending = false
            pendingLines = []
            composerText = ""
            isComposerFocused = false
            questionEcho = nil
            lineHidden = false
            lineSqueezed = false
            bubbleTucked = false
            clearAttachedMetric()
            showRobotLine(AnyMetricsStrings.Generate.greeting)
        }
        viewState.trigger(.reset)
    }

    private func startNew() {
        tuckToken += 1
        // Cock while the result is still up, then let the next turn tumble the bubble in.
        if presentsResult, !reduceMotion, !bubbleTucked {
            bubbleTucked = true
            let token = tuckToken
            Task { @MainActor in
                await Task.yield()
                guard token == tuckToken else { return }
                commitNew(cancelFirst: false)
            }
            return
        }
        commitNew(cancelFirst: false)
    }

    private func cancelLive() {
        tuckToken += 1
        commitNew(cancelFirst: true)
    }

    private func commitNew(cancelFirst: Bool) {
        bubbleTucked = false
        dismissedJobID = requestedJobID
        preparingNew = true
        sending = false
        pendingLines = []
        composerText = ""
        isComposerFocused = false
        questionEcho = nil
        clearAttachedMetric()
        onDismissResult()
        showRobotLine(AnyMetricsStrings.Generate.greeting)
        viewState.trigger(cancelFirst ? .cancel : .reset)
    }

    /// After the bubble has left, cock it while it is invisible so the return trip can tumble.
    private func scheduleBubbleCock() {
        tuckToken += 1
        let token = tuckToken
        guard !reduceMotion else {
            bubbleTucked = true
            return
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 460_000_000)
            guard token == tuckToken, presentsResult else { return }
            bubbleTucked = true
        }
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

    private func clearPreparingNewIfReady() {
        guard preparingNew else { return }
        guard viewState.state.jobID == nil, viewState.state.userLines.isEmpty else { return }
        preparingNew = false
    }

    private var retryButton: some View {
        GenerateDockButton(title: AnyMetricsStrings.Generate.tryAgain, identifier: "generate.retry") {
            AnalyticsEvents.generateRetry()
            startNew()
        }
    }

    private var newButton: some View {
        GenerateDockButton(title: AnyMetricsStrings.Generate.generateNew, identifier: "generate.new") {
            AnalyticsEvents.generateReset(reason: "new")
            startNew()
        }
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

    private func robotHeader(width: CGFloat, robot: CGFloat) -> some View {
        VStack(spacing: 8) {
            ZStack(alignment: .top) {
                face(size: robot)
                robotBubble(maxWidth: Constants.textWidth(in: width))
                    .fixedSize()
                    .rotation3DEffect(
                        .degrees(bubbleSpin),
                        axis: (x: 1, y: 0.28, z: 0),
                        anchor: .center,
                        perspective: 0.5
                    )
                    .scaleEffect(composeShown || reduceMotion ? 1 : 0.96)
                    .padding(.top, robot * (1 - Constants.bubbleOverlapShare))
                    .offset(y: composeShown || reduceMotion ? 0 : -min(200, robot * 1.05))
                    .opacity(composeShown ? 1 : 0)
                    .animation(bubbleMotion, value: composeShown)
                    .allowsHitTesting(composeShown && !choiceOptions.isEmpty)
                    .accessibilityHidden(!composeShown)
            }
            .frame(width: robot, height: robot)
            .offset(y: robot * Constants.robotDropShare)
            addSlot
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Constants.headerTop)
        .allowsHitTesting(composeShown)
    }

    /// Black Pro face is one of the live subscription indicators.
    private var robotFaceStyle: RobotFaceView.Style {
        session.account?.subscription.pro == true ? .premium : .standard
    }

    private func face(size: CGFloat) -> some View {
        RobotFaceView(size: size, kind: faceKind, style: robotFaceStyle, loop: faceLoops)
            .frame(width: size, height: size)
            .offset(y: composeShown || reduceMotion ? 0 : -300)
            .opacity(composeShown ? 1 : 0)
            .animation(faceMotion, value: composeShown)
    }

    private var addSlot: some View {
        Color.clear.frame(height: 34)
    }

    /// The model line list once it has caught the tap. Until then, the text just sent.
    private var visibleUserLines: [String] {
        let stored = viewState.state.userLines
        return stored.count >= pendingLines.count ? stored : pendingLines
    }

    /// Prompt, then each answer the job has stored. A reply still in flight is appended until the dialog catches it.
    private var displayedUserLines: [String] {
        let local = visibleUserLines
        guard let jobID = activeJobID,
              let record = generation.record(jobID: jobID) else { return local }
        var lines: [String] = []
        let prompt = record.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !prompt.isEmpty {
            lines.append(prompt)
        }
        for turn in record.job?.dialog ?? [] {
            let answer = turn.answer?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !answer.isEmpty {
                lines.append(answer)
            }
        }
        if jobID == viewState.state.jobID, local.count > lines.count {
            lines.append(contentsOf: local.suffix(local.count - lines.count))
        }
        return lines
    }

    private var indexedLines: [GenerateMessageLane.Line] {
        guard !preparingNew, !presentsResult else { return [] }
        return displayedUserLines.enumerated().map { GenerateMessageLane.Line(index: $0.offset, text: $0.element) }
    }

    /// Forward somersault while the bubble is parked above the face. Upright once compose is back.
    private var bubbleSpin: Double {
        guard !reduceMotion, !composeShown, bubbleTucked else { return 0 }
        return -200
    }

    /// Light mass. The bubble follows a moment later, so it trails the head on the way out.
    private var exitUp: Animation {
        .spring(response: 0.58, dampingFraction: 0.82)
    }

    /// Drops in from above and settles. A little overshoot keeps the stop from feeling braked.
    private var faceEntrance: Animation {
        .spring(response: 0.5, dampingFraction: 0.76)
    }

    /// Tumbles into the chin slot after the face has started to land.
    private var bubbleEntrance: Animation {
        .spring(response: 0.62, dampingFraction: 0.76)
    }

    /// Rises from below. Heavier than the face, so it sits rather than snaps.
    private var fieldEntrance: Animation {
        .spring(response: 0.56, dampingFraction: 0.8)
    }

    /// Leaves downward without the entrance's settle. The metric is what the eye should catch.
    private var fieldLeave: Animation {
        .spring(response: 0.44, dampingFraction: 0.88)
    }

    private var faceMotion: Animation {
        reduceMotion ? .easeOut(duration: 0.2) : (composeShown ? faceEntrance : exitUp)
    }

    private var bubbleMotion: Animation {
        reduceMotion
            ? .easeOut(duration: 0.2)
            : (composeShown ? bubbleEntrance.delay(0.16) : exitUp.delay(0.05))
    }

    private var fieldMotion: Animation {
        reduceMotion
            ? .easeOut(duration: 0.2)
            : (composeShown ? fieldEntrance.delay(0.1) : fieldLeave)
    }

    private var cardMotion: Animation {
        reduceMotion
            ? .easeOut(duration: 0.2)
            : (presentsResult ? arrive.delay(0.1) : .spring(response: 0.4, dampingFraction: 0.9))
    }

    private var arrive: Animation {
        .spring(response: 0.52, dampingFraction: 0.8)
    }

    private var speech: Animation {
        reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.86)
    }

    private func showRobotLine(_ text: String) {
        robotLineToken += 1
        shownLine = text
        lineHidden = false
        lineSqueezed = false
    }

    /// Inhale, then speak: the old text clears fast, the bubble springs to the new size with a light overshoot, the new text lands last.
    private func updateRobotLine(_ newValue: String) {
        guard !shownLine.isEmpty, shownLine != newValue else {
            showRobotLine(newValue)
            return
        }
        guard !reduceMotion else {
            withAnimation(.easeInOut(duration: 0.2)) {
                showRobotLine(newValue)
            }
            return
        }
        robotLineToken += 1
        let token = robotLineToken
        withAnimation(.easeIn(duration: 0.14)) {
            lineHidden = true
            lineSqueezed = true
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 140_000_000)
            guard token == robotLineToken else { return }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.66)) {
                shownLine = newValue
                lineSqueezed = false
            }
            withAnimation(.easeOut(duration: 0.26).delay(0.07)) {
                lineHidden = false
            }
        }
    }

    private var liveQuestion: BuilderAPI.Question? {
        guard let jobID = viewState.state.jobID,
              let record = generation.record(jobID: jobID),
              record.status == .needsInput,
              let question = record.job?.question,
              !question.text.isEmpty else { return nil }
        return question
    }

    /// Choice buttons inside the robot bubble while the live question text is on screen.
    private var choiceOptions: [String] {
        guard !viewState.state.isAnswering,
              let question = liveQuestion else { return [] }
        let visible = shownLine.isEmpty ? robotLine : shownLine
        guard visible == question.text else { return [] }
        return question.options.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Single honest status while the job is still searching. Clarification replaces it.
    private var showsResearching: Bool {
        guard !preparingNew, !presentsResult, failureMessage == nil, !isCancelled else { return false }
        if !viewState.state.isAnswering, liveQuestion != nil { return false }
        return !displayedUserLines.isEmpty
    }

    private var robotLine: String {
        if preparingNew {
            return AnyMetricsStrings.Generate.greeting
        }
        if !viewState.state.isAnswering, let question = liveQuestion {
            return question.text
        }
        if presentsResult, let questionEcho {
            return questionEcho
        }
        if isCancelled, !presentsResult {
            return AnyMetricsStrings.Generate.cancelled
        }
        if let failure = failureMessage, !presentsResult {
            return failure
        }
        if showsResearching {
            return AnyMetricsStrings.Generate.searching
        }
        return AnyMetricsStrings.Generate.greeting
    }

    private var failureMessage: String? {
        guard completedMetric == nil else { return nil }
        if let error = viewState.state.generationError, !error.isEmpty, !viewState.state.userLines.isEmpty {
            return error
        }
        guard let jobID = viewState.state.jobID,
              let record = generation.record(jobID: jobID) else { return nil }
        guard record.status == .failed || record.job?.status == .failed else { return nil }
        let text = record.job?.error?.message ?? record.failure ?? ""
        return text.isEmpty ? nil : text
    }

    private func robotBubble(maxWidth: CGFloat) -> some View {
        let previews = choiceOptions.isEmpty
            ? []
            : (liveQuestion?.optionPreviews ?? [])
        return RobotLineBubble(
            text: shownLine.isEmpty ? robotLine : shownLine,
            options: choiceOptions,
            optionPreviews: previews,
            textHidden: lineHidden,
            squeezed: lineSqueezed,
            maxWidth: maxWidth,
            onSelectOption: choiceOptions.isEmpty ? nil : { option in
                guard !sending, !viewState.state.isAnswering else { return }
                ImpactHelper.impactButton()
                submitPrompt(option)
            }
        )
        .accessibilityIdentifier("generate.robot")
    }

    private func statusText(_ text: String) -> some View {
        Text(text)
            .font(Constants.examplesFont)
            .foregroundColor(Constants.secondaryColor)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
    }

    private func composer(answer: Bool, waiting: Bool, locked: Bool = false) -> some View {
        GenerateComposer(
            text: Binding(
                get: { composerText },
                set: { newValue in
                    // A focused field writes the old text back after Send. Ignore that echo.
                    if sending, !newValue.isEmpty { return }
                    if locked { return }
                    composerText = newValue
                    if !sending {
                        viewState.trigger(.setDraft(newValue))
                    }
                }
            ),
            isFocused: $isComposerFocused,
            placeholder: waiting
                ? AnyMetricsStrings.Generate.waiting
                : (answer ? AnyMetricsStrings.Generate.answerPlaceholder : AnyMetricsStrings.Generate.placeholder),
            fieldIdentifier: waiting ? "generate.waiting" : (answer ? "generate.answer" : "generate.draft"),
            isWaiting: waiting,
            isLocked: locked,
            onCancel: (waiting && canCancelLiveJob)
                ? {
                    ImpactHelper.impactButton()
                    confirmCancel = true
                }
                : nil,
            onSend: {
                guard !locked else { return }
                let text = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return }
                ImpactHelper.impactButton()
                guard text.count <= GenerationJobService.maximumPromptLength else {
                    viewState.trigger(.send(text))
                    return
                }
                if answer {
                    submitPrompt(text)
                    return
                }
                guard !sending else { return }
                sending = true
                Task { @MainActor in
                    let fresh = await session.refreshAccount()
                    if fresh, outOfCredits {
                        sending = false
                        askForCredits(text)
                        return
                    }
                    submitPrompt(text)
                }
            }
        )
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
