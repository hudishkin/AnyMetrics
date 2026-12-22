import SwiftUI
import MessageUI
import AnyMetricsShared
import VVSI

struct GalleryView: View {

    enum CatalogTab: Hashable {
        case personal
        case gallery
    }

    @State
    var mailResult: Result<MFMailComposeResult, Error>? = nil

    @StateObject
    private var viewState: ViewState<Interactor> = .init(Interactor())
    @StateObject
    private var generateCoordinator = GalleryGenerateCoordinator()
    @Binding
    var allowDismissed: Bool
    var onPickMetric: ((Metric) -> Void)? = nil
    @State
    var searchText: String = ""
    @State
    var catalogTab: CatalogTab
    @State
    var showEmailForm: Bool = false
    @State
    private var formSession = MetricFormSession(tracksFunnel: true)
    @State
    private var isSearchFieldActive = false

    @Environment(\.presentationMode)
    var presentationMode: Binding<PresentationMode>
    @EnvironmentObject
    var mainState: ViewState<MainView.Interactor>
    @ObservedObject
    private var session = AuthSession.shared

    init(allowDismissed: Binding<Bool>, onPickMetric: ((Metric) -> Void)? = nil) {
        _allowDismissed = allowDismissed
        self.onPickMetric = onPickMetric
        _catalogTab = State(initialValue: onPickMetric == nil ? .personal : .gallery)
    }

    var body: some View {
        NavigationView {
            ZStack {
                catalogList
                if viewState.state.showLoading {
                    ProgressView()
                }
                if showsNoResults {
                    NoResultsOverlay(onSend: presentGalleryMail)
                }
            }
            .background {
                SearchFocusObserver(isActive: $isSearchFieldActive)
            }
            .padding(0)
            .navigationTitle(isPicker ? AnyMetricsStrings.Gallery.title : AnyMetricsStrings.Metric.Add.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isPicker {
                    Button(AnyMetricsStrings.Common.close) {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            }
            .onReceive(viewState.notifications, perform: handleNotification)
            .alert(
                AnyMetricsStrings.Common.error,
                isPresented: errorAlertBinding
            ) {
                Button(AnyMetricsStrings.Common.ok, role: .cancel) {
                    viewState.trigger(.clearError)
                }
            } message: {
                Text(viewState.state.errorMessage ?? "")
            }
            .alert(
                AnyMetricsStrings.Metric.Actions.sure,
                isPresented: deleteAlertBinding
            ) {
                Button(AnyMetricsStrings.Metric.Actions.confirmDelete, role: .destructive) {
                    viewState.trigger(.confirmDeletePersonal)
                }
                Button(AnyMetricsStrings.Common.close, role: .cancel) {
                    viewState.trigger(.cancelDeletePersonal)
                }
            } message: {
                Text(AnyMetricsStrings.Metric.Actions.deleteMessage)
            }
            .sheet(isPresented: $showEmailForm) {
                MailView(result: self.$mailResult) { compose in
                    compose.setSubject(AnyMetricsStrings.Gallery.Message.subject)
                    compose.setToRecipients([AppConfig.emailForReport])
                }
            }
            .sheet(isPresented: signInBinding) {
                ProfileView(dismissOnSignIn: true)
            }
            .sheet(isPresented: topUpBinding) {
                TopUpSheet(
                    balance: session.account?.balance ?? 0,
                    paid: session.account?.paid ?? false,
                    onPurchased: { viewState.trigger(.topUpPurchased) },
                    onClose: { viewState.trigger(.closeTopUp) }
                )
            }
            .sheet(isPresented: addMenuBinding) {
                NewMetricView(
                    allowDismissed: $allowDismissed,
                    formSession: formSession,
                    callback: { metric in
                        formSession.markSaved()
                        viewState.trigger(
                            .addMetric(
                                metric,
                                source: AnalyticsEvents.Source.custom,
                                galleryGroup: nil,
                                storeInPersonal: true,
                                dismissGallery: true,
                                isPicker: isPicker
                            )
                        )
                    }
                )
            }
        }
        .listStyle(PlainListStyle())
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: catalogDetailIsOpen ? .automatic : .always)
        )
        .tint(AnyMetricsAsset.Assets.baseText.swiftUIColor)
        .onChange(of: searchText, perform: { _ in triggerCatalogSearch() })
        .onChange(of: mainState.state.personalMetrics, perform: { _ in triggerCatalogSearch() })
        .onAppear(perform: onAppearGallery)
        .onReceive(PushNotificationService.shared.$pendingJobID) { jobID in
            guard jobID != nil else { return }
            openPendingPushJobIfNeeded()
        }
        .background {
            GenerateLiveRouteMonitor(screenOpen: viewState.state.showGenerate) { jobID in
                generateCoordinator.sync(liveJobID: jobID)
            }
        }
        .onChange(of: viewState.state.showGenerate, perform: handleGenerateOpenChange)
        .onChange(of: viewState.state.showAddMenu, perform: handleAddMenuChange)
        .onChange(of: viewState.state.showSignIn) { shown in
            if shown {
                allowDismissed = false
            }
        }
    }

    private var catalogList: some View {
        List {
            if !isSearchFieldActive {
                CatalogActions(
                    showGenerate: generateOpenBinding,
                    showAddMenu: addMenuBinding,
                    showImportMenu: importMenuBinding,
                    generateJobID: generateCoordinator.jobID,
                    generateRoute: generateCoordinator.routeToken,
                    generateReopen: generateCoordinator.reopen,
                    freeAttempts: freeAttempts,
                    onGenerate: { viewState.trigger(.tapGenerate) },
                    onDismissResult: { generateCoordinator.dismissResult() },
                    onRememberJob: { generateCoordinator.rememberJob($0) },
                    onImported: { metric in
                        viewState.trigger(.setImportMenuOpen(false))
                        viewState.trigger(
                            .addMetric(
                                metric,
                                source: AnalyticsEvents.Source.imported,
                                galleryGroup: nil,
                                storeInPersonal: true,
                                dismissGallery: true,
                                isPicker: isPicker
                            )
                        )
                    }
                )
            }

            Picker(AnyMetricsStrings.Catalog.personal, selection: $catalogTab) {
                Text(AnyMetricsStrings.Catalog.personal)
                    .tag(CatalogTab.personal)
                    .accessibilityIdentifier("catalog.tab.personal")
                Text(AnyMetricsStrings.Gallery.title)
                    .tag(CatalogTab.gallery)
                    .accessibilityIdentifier("catalog.tab.gallery")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .listRowSeparator(.hidden)
            .galleryListRowSurface()
            .accessibilityIdentifier("catalog.tabs")

            if isSearching {
                personalSection
                catalogSection
            } else if catalogTab == .personal {
                personalSection
            } else {
                catalogSection
            }
        }
    }

    private var personalSection: some View {
        PersonalSection(
            items: viewState.state.personalItems,
            isSearching: isSearching,
            showsEmptyOnPersonalTab: !isSearching && catalogTab == .personal,
            isPicker: isPicker,
            dashboardIDs: Set(mainState.state.metrics.keys),
            onAdd: { metric in
                viewState.trigger(
                    .addMetric(
                        metric,
                        source: AnalyticsEvents.Source.custom,
                        galleryGroup: nil,
                        storeInPersonal: false,
                        dismissGallery: false,
                        isPicker: isPicker
                    )
                )
            },
            onRemoveFromDashboard: { viewState.trigger(.removeFromDashboard($0)) },
            onRequestDelete: { viewState.trigger(.requestDeletePersonal($0)) }
        )
    }

    @ViewBuilder
    private var catalogSection: some View {
        if !showsNoResults {
            CatalogSection(
                groups: viewState.state.galleryItems,
                isPicker: isPicker,
                dashboardIDs: Set(mainState.state.metrics.keys),
                onAdd: { metric, groupName in
                    viewState.trigger(
                        .addMetric(
                            metric,
                            source: AnalyticsEvents.Source.gallery,
                            galleryGroup: groupName,
                            storeInPersonal: false,
                            dismissGallery: false,
                            isPicker: isPicker
                        )
                    )
                },
                onRemoveFromDashboard: { viewState.trigger(.removeFromDashboard($0)) },
                onLockedAdd: { viewState.trigger(.tapLockedPro) }
            )
        }
    }

    private var isPicker: Bool { onPickMetric != nil }

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool { !trimmedSearch.isEmpty }

    private var catalogDetailIsOpen: Bool {
        viewState.state.showGenerate || viewState.state.showImportMenu
    }

    private var showsNoResults: Bool {
        if viewState.state.showLoading { return false }
        if isSearching {
            return viewState.state.personalItems.isEmpty && viewState.state.galleryItems.isEmpty
        }
        return catalogTab == .gallery && viewState.state.showSendRequestMetric
    }

    private var freeAttempts: String? {
        guard let account = session.account else { return nil }
        return BalanceLabel.freeCaption(balance: account.balance, paid: account.paid)
    }

    private var generateOpenBinding: Binding<Bool> {
        Binding(
            get: { viewState.state.showGenerate },
            set: { viewState.trigger(.setGenerateOpen($0)) }
        )
    }

    private var addMenuBinding: Binding<Bool> {
        Binding(
            get: { viewState.state.showAddMenu },
            set: { viewState.trigger(.setAddMenuOpen($0)) }
        )
    }

    private var importMenuBinding: Binding<Bool> {
        Binding(
            get: { viewState.state.showImportMenu },
            set: { viewState.trigger(.setImportMenuOpen($0)) }
        )
    }

    private var signInBinding: Binding<Bool> {
        Binding(
            get: { viewState.state.showSignIn },
            set: { open in
                guard !open else { return }
                finishSignIn()
            }
        )
    }

    private var topUpBinding: Binding<Bool> {
        Binding(
            get: { viewState.state.showTopUp },
            set: { open in
                if !open {
                    viewState.trigger(.closeTopUp)
                }
            }
        )
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { viewState.state.errorMessage != nil },
            set: { if !$0 { viewState.trigger(.clearError) } }
        )
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(
            get: { viewState.state.personalPendingDelete != nil },
            set: { if !$0 { viewState.trigger(.cancelDeletePersonal) } }
        )
    }

    private func onAppearGallery() {
        viewState.trigger(.onAppear(isPicker: isPicker))
        triggerCatalogSearch()
        generateCoordinator.adoptIfNeeded(screenOpen: viewState.state.showGenerate)
        openPendingPushJobIfNeeded()
    }

    private func openPendingPushJobIfNeeded() {
        guard let jobID = PushNotificationService.shared.takePendingJobID() else { return }
        generateCoordinator.open(jobID: jobID)
        viewState.trigger(.tapGenerate)
    }

    private func triggerCatalogSearch() {
        viewState.trigger(
            .search(
                trimmedSearch,
                personal: Array(mainState.state.personalMetrics.values)
            )
        )
    }

    private func finishSignIn() {
        let signedIn = session.hasSession
        let isPro = session.account?.subscription.pro == true
        viewState.trigger(.signInDismissed(isSignedIn: signedIn, isPro: isPro))
        if !signedIn, !catalogDetailIsOpen, !viewState.state.showAddMenu {
            allowDismissed = true
        }
    }

    private func handleGenerateOpenChange(_ shown: Bool) {
        if shown, !session.hasSession {
            viewState.trigger(.setGenerateOpen(false))
            allowDismissed = false
            viewState.trigger(.tapGenerate)
            return
        }
        if !shown, viewState.state.showSignIn {
            return
        }
        allowDismissed = !shown
        guard !shown else { return }
        generateCoordinator.publishClosedJob()
        Task { @MainActor in
            guard !viewState.state.showGenerate else { return }
            generateCoordinator.sync(liveJobID: GenerationJobService.shared.live?.jobId)
        }
    }

    private func handleAddMenuChange(_ shown: Bool) {
        if shown {
            allowDismissed = false
            formSession.begin()
        } else {
            formSession.abandonIfNeeded()
            if !viewState.state.showGenerate && !viewState.state.showSignIn {
                allowDismissed = true
            }
        }
    }

    private func handleNotification(_ notification: VNotification) {
        switch notification {
        case .error(let message):
            if !message.isEmpty {
                // Also mirrored into state by interactor for the alert binding.
                _ = message
            }
        case .metricReady(let metric, let source, let galleryGroup, let storeInPersonal, let dismissGallery, let isPicker):
            applyMetricReady(
                metric,
                source: source,
                galleryGroup: galleryGroup,
                storeInPersonal: storeInPersonal,
                dismissGallery: dismissGallery,
                isPicker: isPicker
            )
        case .deletePersonalMetric(let id):
            mainState.trigger(.deletePersonalMetric(id))
        case .removeFromDashboard(let id):
            mainState.trigger(.removeMetric(id))
        case .migratePersonalCatalog:
            mainState.trigger(.migratePersonalCatalog)
        case .reloadGallery:
            viewState.trigger(.onAppear(isPicker: isPicker))
            triggerCatalogSearch()
        }
    }

    private func applyMetricReady(
        _ metric: Metric,
        source: String,
        galleryGroup: String?,
        storeInPersonal: Bool,
        dismissGallery: Bool,
        isPicker: Bool
    ) {
        if isPicker, let onPickMetric {
            onPickMetric(metric)
            presentationMode.wrappedValue.dismiss()
            return
        }
        let alreadyOnDashboard = mainState.state.metrics[metric.id] != nil
        let alreadyPersonal = mainState.state.personalMetrics[metric.id] != nil
        if !alreadyOnDashboard && !alreadyPersonal {
            AnalyticsEvents.metricAdded(
                source: source,
                type: metric.type,
                resultKind: metric.resultKind,
                galleryId: source == AnalyticsEvents.Source.gallery ? metric.id.uuidString : nil,
                galleryGroup: galleryGroup
            )
        }
        if source == AnalyticsEvents.Source.custom && storeInPersonal {
            mainState.trigger(.saveMetricForm(metric))
        } else if source == AnalyticsEvents.Source.gallery,
                  let personal = mainState.state.personalMetrics[metric.id] {
            mainState.trigger(.addMetricAndRefresh(personal))
        } else if storeInPersonal || alreadyPersonal {
            mainState.trigger(.addPersonalMetricAndRefresh(metric))
        } else {
            mainState.trigger(.addMetricAndRefresh(metric))
        }
        if dismissGallery {
            presentationMode.wrappedValue.dismiss()
        }
    }

    private func presentGalleryMail() {
        if MFMailComposeViewController.canSendMail() {
            showEmailForm = true
            return
        }
        if let url = URL(string: "mailto:\(AppConfig.emailForReport)") {
            UIApplication.shared.open(url)
        }
    }
}

#if DEBUG
struct Previews_GalleryView_Previews: PreviewProvider {
    static var previews: some View {
        GalleryView(allowDismissed: .constant(true))
            .preferredColorScheme(.light)
            .environmentObject(ViewState(MainView.Interactor()))
    }
}
#endif
