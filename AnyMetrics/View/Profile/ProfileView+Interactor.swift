import AuthenticationServices
import Combine
import Foundation
import VVSI

extension ProfileView {
    final class Interactor: ViewStateInteractorProtocol, InitialStateProtocol {

        typealias S = VState
        typealias A = VAction
        typealias N = VNotification

        let notifications: PassthroughSubject<N, Never> = .init()
        var initialState: VState = .init()

        private var generation = 0
        private var sessionTokens = Set<AnyCancellable>()
        private var observingSession = false
        private var currentState: CurrentState<S>?
        private var currentUpdater: StateUpdater<S>?

        @MainActor
        func execute(
            _ state: @escaping CurrentState<S>,
            _ action: VAction,
            _ updater: @escaping StateUpdater<S>
        ) {
            currentState = state
            currentUpdater = updater
            switch action {
            case .appear:
                startObservingSessionIfNeeded()
                Task { await self.reload(updater: updater) }
            case .load:
                Task { await self.reload(updater: updater) }
            case .logOut:
                Task { await self.logOut(updater: updater) }
            case .deleteAccount:
                Task { await self.deleteAccount(updater: updater) }
            case .signIn(let provider):
                Task { await self.signIn(provider, updater: updater) }
            }
        }

        @MainActor
        private func startObservingSessionIfNeeded() {
            guard !observingSession else { return }
            observingSession = true

            Publishers.CombineLatest(
                AuthSession.shared.$isSignedIn,
                AuthSession.shared.$account
            )
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, account in
                Task { @MainActor in
                    await self?.handleSessionChange(account: account)
                }
            }
            .store(in: &sessionTokens)
        }

        @MainActor
        private func handleSessionChange(account: BuilderAPI.Account?) async {
            guard let state = currentState, let updater = currentUpdater else { return }
            guard let phase = await state()?.phase else { return }

            if case .account(let current) = phase,
               let account,
               account.user.id == current.user.id,
               account != current {
                await updater { $0.phase = .account(account) }
                return
            }

            guard !sessionMatchesPhase(phase) else { return }
            await reload(updater: updater)
        }

        @MainActor
        private func sessionMatchesPhase(_ phase: Phase) -> Bool {
            let hasSession = AuthSession.shared.hasSession || AuthSession.shared.isSignedIn
            switch phase {
            case .loading:
                return true
            case .account:
                return hasSession
            case .signIn:
                return !hasSession
            case .failed(let signedIn):
                return signedIn == hasSession
            }
        }

        @MainActor
        private func reload(updater: @escaping StateUpdater<S>) async {
            let token = nextGeneration()
            let previous = await currentState?()?.phase
            let cachedAccount = AuthSession.shared.account
            await updater {
                if let cachedAccount {
                    $0.phase = .account(cachedAccount)
                } else if case .account = $0.phase {
                    $0.phase = .loading
                } else if case .signIn = $0.phase {
                    // Keep sign-in buttons visible while re-checking session.
                } else {
                    $0.phase = .loading
                }
            }
            if cachedAccount != nil, previous?.isSignedIn != true {
                notifications.send(.signedIn)
            }
            if !AuthSession.shared.isReady {
                await AuthSession.shared.restore()
            }
            guard isCurrent(token) else { return }

            if AuthSession.shared.hasSession || AuthSession.shared.isSignedIn {
                await loadAccount(token: token, updater: updater)
            } else {
                await loadProviders(token: token, updater: updater)
            }
        }

        @MainActor
        private func loadAccount(token: Int, updater: @escaping StateUpdater<S>) async {
            do {
                let account = try await AuthSession.shared.authorized { client in
                    try await client.me()
                }
                guard isCurrent(token) else { return }
                AuthSession.shared.remember(account)
                await applyAccount(account, updater: updater)
            } catch let error as BuilderAPI.ClientError where error.isUnauthorized {
                guard isCurrent(token) else { return }
                await loadProviders(token: token, updater: updater)
            } catch {
                guard isCurrent(token) else { return }
                if let cached = AuthSession.shared.account {
                    await applyAccount(cached, updater: updater)
                } else {
                    await updater {
                        $0.phase = .failed(signedIn: true)
                        $0.isSubmitting = false
                    }
                }
                notifications.send(.error(message(for: error)))
            }
        }

        @MainActor
        private func loadProviders(token: Int, updater: @escaping StateUpdater<S>) async {
            do {
                let providers = try await fetchProviders()
                guard isCurrent(token) else { return }
                if AuthSession.shared.hasSession || AuthSession.shared.isSignedIn {
                    await loadAccount(token: token, updater: updater)
                    return
                }
                await updater {
                    $0.phase = .signIn(providers: providers, signingIn: nil)
                    $0.isSubmitting = false
                }
            } catch {
                guard isCurrent(token) else { return }
                if AuthSession.shared.hasSession || AuthSession.shared.isSignedIn {
                    await loadAccount(token: token, updater: updater)
                    return
                }
                await updater {
                    $0.phase = .failed(signedIn: false)
                    $0.isSubmitting = false
                }
                notifications.send(.error(message(for: error)))
            }
        }

        @MainActor
        private func applyAccount(
            _ account: BuilderAPI.Account,
            updater: @escaping StateUpdater<S>
        ) async {
            let wasSignedIn = await currentState?()?.phase.isSignedIn == true
            await updater {
                $0.phase = .account(account)
                $0.isSubmitting = false
            }
            if !wasSignedIn {
                notifications.send(.signedIn)
            }
        }

        @MainActor
        private func logOut(updater: @escaping StateUpdater<S>) async {
            let token = nextGeneration()
            await updater { $0.isSubmitting = true }
            do {
                try await AuthSession.shared.logOut()
                guard isCurrent(token) else { return }
                AnalyticsEvents.signOut()
                await showSignedOut(token: token, updater: updater)
            } catch let error as BuilderAPI.ClientError where error.isUnauthorized {
                guard isCurrent(token) else { return }
                AnalyticsEvents.signOut()
                await showSignedOut(token: token, updater: updater)
            } catch {
                guard isCurrent(token) else { return }
                await updater { $0.isSubmitting = false }
                notifications.send(.error(message(for: error)))
            }
        }

        @MainActor
        private func deleteAccount(updater: @escaping StateUpdater<S>) async {
            let token = nextGeneration()
            await updater { $0.isSubmitting = true }
            do {
                try await AuthSession.shared.deleteAccount()
                guard isCurrent(token) else { return }
                AnalyticsEvents.accountDeleted()
                await showSignedOut(token: token, updater: updater)
            } catch {
                guard isCurrent(token) else { return }
                if AuthSession.shared.hasSession || AuthSession.shared.isSignedIn {
                    await updater { $0.isSubmitting = false }
                } else {
                    AnalyticsEvents.accountDeleted()
                    await showSignedOut(token: token, updater: updater)
                }
                notifications.send(.error(message(for: error)))
            }
        }

        @MainActor
        private func signIn(
            _ provider: BuilderAPI.SignInProvider,
            updater: @escaping StateUpdater<S>
        ) async {
            let token = nextGeneration()
            AnalyticsEvents.signInStarted(provider: provider.rawValue)
            await updater {
                if case .signIn(let providers, _) = $0.phase {
                    $0.phase = .signIn(providers: providers, signingIn: provider)
                }
            }
            do {
                let account = try await ProviderSignIn.signIn(provider)
                guard isCurrent(token) else { return }
                AnalyticsEvents.signInCompleted(provider: provider.rawValue)
                await applyAccount(account, updater: updater)
            } catch {
                guard isCurrent(token) else { return }
                await updater {
                    if case .signIn(let providers, _) = $0.phase {
                        $0.phase = .signIn(providers: providers, signingIn: nil)
                    }
                }
                if !isCancellation(error) {
                    AnalyticsEvents.signInFailed(provider: provider.rawValue, error: error)
                    notifications.send(.error(message(for: error)))
                }
            }
        }

        @MainActor
        private func showSignedOut(token: Int, updater: @escaping StateUpdater<S>) async {
            await updater {
                $0.phase = .loading
                $0.isSubmitting = false
            }
            await loadProviders(token: token, updater: updater)
        }

        private func fetchProviders() async throws -> [BuilderAPI.SignInProvider] {
            let server = APIServerStore.shared.current
            let client = APIClient(
                baseURL: server.baseURL,
                token: nil,
                transport: APIClient.urlSession
            )
            return try await client.signInProviders().providers
        }

        private func nextGeneration() -> Int {
            generation += 1
            return generation
        }

        private func isCurrent(_ token: Int) -> Bool {
            token == generation
        }

        private func isCancellation(_ error: Error) -> Bool {
            if error is CancellationError { return true }
            if let signIn = error as? ProviderSignInError, case .cancelled = signIn { return true }
            if let authorization = error as? ASAuthorizationError, authorization.code == .canceled { return true }
            if let web = error as? ASWebAuthenticationSessionError, web.code == .canceledLogin { return true }
            return false
        }

        private func message(for error: Error) -> String {
            if let signIn = error as? ProviderSignInError {
                switch signIn {
                case .cancelled:
                    return ""
                case .notConfigured(let provider):
                    return AnyMetricsStrings.Profile.providerNotConfigured(providerName(provider))
                case .failed(let text):
                    return text
                }
            }
            if let client = error as? BuilderAPI.ClientError {
                if let text = client.failure?.message, !text.isEmpty {
                    return text
                }
                switch client {
                case .missingSession:
                    return AnyMetricsStrings.Profile.loadFailed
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

        private func providerName(_ provider: BuilderAPI.SignInProvider) -> String {
            switch provider {
            case .apple:
                return "Apple"
            case .google:
                return "Google"
            case .github:
                return "GitHub"
            }
        }
    }
}
