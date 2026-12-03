import Foundation
import VVSI

extension ProfileView {

    enum Phase: Equatable {
        case loading
        case account(BuilderAPI.Account)
        case signIn(providers: [BuilderAPI.SignInProvider], signingIn: BuilderAPI.SignInProvider?)
        /// Providers or `/me` failed. `signedIn` controls retry + logout affordances.
        case failed(signedIn: Bool)
    }

    struct VState: StateProtocol {
        var phase: Phase = .loading
        var isSubmitting = false
    }

    enum VAction: ActionProtocol {
        case appear
        case load
        case logOut
        case deleteAccount
        case signIn(BuilderAPI.SignInProvider)
    }

    enum VNotification: NotificationProtocol {
        case error(String)
        case signedIn
    }
}

extension ProfileView.Phase {
    var isSignedIn: Bool {
        switch self {
        case .account, .failed(signedIn: true):
            return true
        case .loading, .signIn, .failed(signedIn: false):
            return false
        }
    }
}
