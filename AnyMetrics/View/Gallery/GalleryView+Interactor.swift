//
//  GalleryViewModel.swift
//  AnyMetrics
//
//  Created by Simon Hudishkin on 21.06.2022.
//

import Foundation
import Combine
import AnyMetricsShared
import VVSI

extension GalleryView {
    final class Interactor: ViewStateInteractorProtocol, InitialStateProtocol {
        typealias S = VState
        typealias A = VAction
        typealias N = VNotification

        let notifications: PassthroughSubject<N, Never> = .init()
        var initialState: VState = .init()

        private var allGallery: [GalleryItem] = []
        private var tokens = Set<AnyCancellable>()
        private var searchTask: Task<Void, Never>?
        private var lastQuery = ""
        private var lastPersonal: [Metric] = []
        private var didLogOpen = false

        private static let searchDebounceNanos: UInt64 = 150_000_000

        @MainActor
        func execute(
            _ state: @escaping CurrentState<S>,
            _ action: VAction,
            _ updater: @escaping StateUpdater<S>
        ) {
            switch action {
            case .onAppear(let isPicker):
                if !didLogOpen {
                    didLogOpen = true
                    AnalyticsEvents.galleryOpened(
                        entry: isPicker
                            ? AnalyticsEvents.GalleryEntry.onboarding
                            : AnalyticsEvents.GalleryEntry.main
                    )
                }
                notifications.send(.migratePersonalCatalog)
                load(updater: updater)

            case .search(let text, let personal):
                search(text: text, personal: personal, updater: updater)

            case .tapGenerate:
                Task { @MainActor in
                    await updater {
                        // Keychain (`hasSession`), not `isSignedIn` — latter lags until restore().
                        if AuthSession.shared.hasSession {
                            $0.afterSignIn = nil
                            $0.showGenerate = true
                        } else {
                            $0.afterSignIn = .generate
                            $0.showSignIn = true
                        }
                    }
                }

            case .tapLockedPro:
                Task { @MainActor in
                    AnalyticsEvents.proFeatureLockedTapped(feature: AnalyticsEvents.ProFeature.galleryItem)
                    await updater {
                        if AuthSession.shared.hasSession {
                            $0.showTopUp = true
                        } else {
                            $0.afterSignIn = .unlockPro
                            $0.showSignIn = true
                        }
                    }
                }

            case .signInDismissed(let isSignedIn, let isPro):
                Task { @MainActor in
                    let current = await state()
                    let after = current?.afterSignIn
                    await updater {
                        $0.showSignIn = false
                        $0.afterSignIn = nil
                    }
                    guard isSignedIn else { return }
                    switch after {
                    case .unlockPro:
                        if isPro {
                            notifications.send(.reloadGallery)
                        } else {
                            await updater { $0.showTopUp = true }
                        }
                    case .generate:
                        await updater { $0.showGenerate = true }
                    case .none:
                        break
                    }
                }

            case .setGenerateOpen(let open):
                Task { @MainActor in
                    await updater { $0.showGenerate = open }
                }

            case .setAddMenuOpen(let open):
                Task { @MainActor in
                    await updater { $0.showAddMenu = open }
                }

            case .setImportMenuOpen(let open):
                Task { @MainActor in
                    await updater { $0.showImportMenu = open }
                }

            case .closeTopUp:
                Task { @MainActor in
                    await updater { $0.showTopUp = false }
                }

            case .topUpPurchased:
                Task { @MainActor in
                    await updater { $0.showTopUp = false }
                    notifications.send(.reloadGallery)
                }

            case .addMetric(let metric, let source, let galleryGroup, let storeInPersonal, let dismissGallery, let isPicker):
                Task { @MainActor in
                    var metric = metric
                    if source == AnalyticsEvents.Source.gallery {
                        metric = StarterMetric.applyingCollectionGradient(to: metric)
                    }
                    ImpactHelper.success()
                    if dismissGallery, !isPicker {
                        await updater { $0.showAddMenu = false }
                    }
                    notifications.send(
                        .metricReady(
                            metric,
                            source: source,
                            galleryGroup: galleryGroup,
                            storeInPersonal: storeInPersonal,
                            dismissGallery: dismissGallery,
                            isPicker: isPicker
                        )
                    )
                }

            case .removeFromDashboard(let id):
                notifications.send(.removeFromDashboard(id))

            case .requestDeletePersonal(let metric):
                Task { @MainActor in
                    await updater { $0.personalPendingDelete = metric }
                }

            case .confirmDeletePersonal:
                Task { @MainActor in
                    let current = await state()
                    let id = current?.personalPendingDelete?.id
                    await updater { $0.personalPendingDelete = nil }
                    if let id {
                        notifications.send(.deletePersonalMetric(id))
                    }
                }

            case .cancelDeletePersonal:
                Task { @MainActor in
                    await updater { $0.personalPendingDelete = nil }
                }

            case .clearError:
                Task { @MainActor in
                    await updater { $0.errorMessage = nil }
                }
            }
        }

        private func load(updater: @escaping StateUpdater<S>) {
            Task { @MainActor in
                await updater { $0.showLoading = true }
            }

            GalleryService.load()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] result in
                    Task { @MainActor in
                        await updater { $0.showLoading = false }
                    }

                    if case .failure(let error) = result {
                        let message = Self.message(for: error)
                        debugPrint(message)
                        self?.notifications.send(.error(message))
                        Task { @MainActor in
                            await updater { $0.errorMessage = message }
                        }
                    }
                } receiveValue: { [weak self] metrics in
                    guard let self else { return }
                    self.allGallery = metrics
                    let query = self.lastQuery
                    let personal = self.lastPersonal
                    Task { @MainActor in
                        if query.isEmpty {
                            await updater {
                                $0.galleryItems = metrics
                                $0.showSendRequestMetric = metrics.isEmpty
                            }
                        } else {
                            let personalResult = CatalogSearch.personal(metrics: personal, query: query)
                            let galleryResult = CatalogSearch.gallery(items: metrics, query: query)
                            await updater {
                                $0.personalItems = personalResult
                                $0.galleryItems = galleryResult
                                $0.showSendRequestMetric = false
                            }
                        }
                    }
                }
                .store(in: &tokens)
        }

        private func search(
            text: String,
            personal: [Metric],
            updater: @escaping StateUpdater<S>
        ) {
            searchTask?.cancel()

            let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
            lastQuery = query
            lastPersonal = personal

            if query.isEmpty {
                let sortedPersonal = personal.sorted { $0.created > $1.created }
                let gallery = allGallery
                searchTask = Task { @MainActor in
                    await updater {
                        $0.personalItems = sortedPersonal
                        $0.galleryItems = gallery
                        $0.showSendRequestMetric = gallery.isEmpty
                    }
                }
                return
            }

            let gallerySource = allGallery
            searchTask = Task(priority: .utility) {
                do {
                    try await Task.sleep(nanoseconds: Self.searchDebounceNanos)
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }

                let personalResult = CatalogSearch.personal(metrics: personal, query: query)
                let galleryResult = CatalogSearch.gallery(items: gallerySource, query: query)
                guard !Task.isCancelled else { return }

                await updater {
                    $0.personalItems = personalResult
                    $0.galleryItems = galleryResult
                    $0.showSendRequestMetric = false
                }
            }
        }

        private static func message(for error: Error) -> String {
            if let client = error as? BuilderAPI.ClientError {
                if let text = client.failure?.message, !text.isEmpty {
                    return text
                }
                switch client {
                case .missingSession:
                    return AnyMetricsStrings.Error.httpStatus(401)
                case .status(let code, _):
                    return AnyMetricsStrings.Error.httpStatus(code)
                case .transport(let urlError):
                    return ErrorMessageFormatter.message(for: urlError as Error)
                case .invalidResponse:
                    return AnyMetricsStrings.Error.invalidResponse
                }
            }
            return ErrorMessageFormatter.message(for: error)
        }
    }
}
