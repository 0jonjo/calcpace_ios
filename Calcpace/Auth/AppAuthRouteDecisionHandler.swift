import AuthenticationServices
import HotwireNative
import UIKit

/// Guards every in-app navigation that touches app_auth, however the path is
/// spelled (see `AppAuthPaths`). As in the Android app
/// (AppAuthRouteDecisionHandler.kt):
///
/// - /app_auth/google and /app_auth/strava, the site's in-app sign-in
///   buttons, run the sign-in in a web authentication session instead
///   (`AppAuthBrowser`). See `AppAuth`.
/// - /app_auth/connect/garmin and /app_auth/connect/strava, the buttons that
///   connect an account, take the same trip.
/// - /app_auth/apple, the iPhone's "Sign in with Apple" button, runs Apple's
///   own sheet (`AppleSignIn`).
/// - /app_auth/redeem and /app_auth/connect/redeem load only when `AppAuth`
///   built that exact URL. A redeem link anywhere else (a bio, a run name, a
///   page the athlete was sent to) would sign the WebView into someone
///   else's account, or connect someone else's Garmin to this one.
/// - Exactly /app_auth/failed loads: the sign-in page with the site's error,
///   where `AppleSignIn` sends a sign-in that got no ticket. It signs no one
///   in, so it needs no more guarding than that.
/// - Everything else there is refused.
///
/// It matches on the host alone, as broadly as the in-app navigation handler
/// after it, so nothing it refuses can slip through on another scheme or
/// port. Registered first, before the CSV export and in-app navigation.
final class AppAuthRouteDecisionHandler: RouteDecisionHandler {
    let name = "app-auth"

    private let auth: AppAuth
    private let open: (AppAuth.Trip, Navigating) -> Void

    /// `open` starts the sign-in or the connection; the tests stand in for the browser.
    init(auth: AppAuth = .shared, open: @escaping (AppAuth.Trip, Navigating) -> Void = AppAuthRouteDecisionHandler.openTrip) {
        self.auth = auth
        self.open = open
    }

    func matches(proposal: VisitProposal, configuration: Navigator.Configuration) -> Bool {
        AppAuthPaths.isGuarded(proposal.url.absoluteString, host: configuration.startLocation.host)
    }

    func handle(proposal: VisitProposal, configuration: Navigator.Configuration, navigator: Navigating) -> Router.Decision {
        let location = proposal.url
        guard IncomingLink.isSite(location, rootURL: configuration.startLocation) else { return .cancel }

        if let provider = AppAuthPaths.provider(of: location.absoluteString) {
            open(.signIn(provider: provider), navigator)
            return .cancel
        }

        if let account = AppAuthPaths.connection(of: location.absoluteString) {
            open(.connect(account: account), navigator)
            return .cancel
        }

        if AppAuthPaths.isRedeem(location.absoluteString) && auth.takeExpectedRedeem(location) {
            return .navigate
        }

        if AppAuthPaths.isFailed(location.absoluteString) {
            return .navigate
        }

        return .cancel
    }

    static func openTrip(_ trip: AppAuth.Trip, _ navigator: Navigating) {
        Task { @MainActor in
            if trip == .signIn(provider: AppleSignIn.provider) {
                AppleSignIn.shared.signIn(navigator: navigator)
            } else {
                AppAuthBrowser.shared.open(trip, navigator: navigator)
            }
        }
    }
}

/// The web authentication session a sign-in, or the connection of an
/// account, runs in, one at a time: a tap
/// while one is open, or while Sign in with Apple is under way, is ignored.
/// The session is held until it finishes (iOS tears it down if it is let
/// go), and shares Safari's cookies
/// (prefersEphemeralWebBrowserSession off) so a password manager or a
/// provider already signed in there helps; the site never hands over a
/// session it finds there, and always shows the provider's account choice.
///
/// A good callback routes the WebView to the redeem; anything else (the
/// athlete closing the sheet, a callback that isn't the site's, a sign-in
/// that expired) leaves the app where it was, with nothing to show.
@MainActor
final class AppAuthBrowser: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = AppAuthBrowser()

    private var session: ASWebAuthenticationSession?
    // Which session a callback belongs to: one that couldn't start may still
    // call back with its error, after the next has begun.
    private var attempt = 0
    private var anchor: UIWindow?
    private weak var navigator: Navigating?

    private let auth: AppAuth
    private let otherIsBusy: @MainActor () -> Bool

    /// `otherIsBusy` is Sign in with Apple's; the tests stand in for it.
    init(auth: AppAuth = .shared, otherIsBusy: @escaping @MainActor () -> Bool = { AppleSignIn.shared.isBusy }) {
        self.auth = auth
        self.otherIsBusy = otherIsBusy
        super.init()
    }

    var isBusy: Bool { session != nil }

    func open(_ trip: AppAuth.Trip, navigator: Navigating) {
        // The sheet needs a window on screen to come up from. Another
        // sign-in under way would have its verifier replaced by this one's.
        let rootURL = auth.rootURL
        guard session == nil, !otherIsBusy(),
              let window = navigator.rootViewController.viewIfLoaded?.window,
              let host = rootURL.host,
              let start = auth.begin(trip)
        else { return }

        attempt += 1
        let current = attempt
        // The https callback (iOS 17.4): the session fails to start unless the
        // site's apple-app-site-association names the app under
        // webcredentials (see AppAuth).
        let callback = ASWebAuthenticationSession.Callback.https(host: host, path: AppAuth.callbackPath)
        let session = ASWebAuthenticationSession(url: start, callback: callback) { [weak self] callbackURL, _ in
            let answer = callbackURL.flatMap { AppAuth.callback(from: $0, rootURL: rootURL) }
            Task { @MainActor [weak self] in self?.finish(current, answer: answer) }
        }
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false

        self.session = session
        self.anchor = window
        self.navigator = navigator
        if !session.start() { finish(current, answer: nil) }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        anchor ?? ASPresentationAnchor()
    }

    private func finish(_ attempt: Int, answer: AppAuth.Callback?) {
        guard attempt == self.attempt, session != nil else { return }

        let navigator = navigator
        session = nil
        anchor = nil
        self.navigator = nil

        guard let answer, let navigator,
              let redeem = auth.redeemLocation(ticket: answer.ticket, connect: answer.connect)
        else { return }
        navigator.route(redeem)
    }
}
