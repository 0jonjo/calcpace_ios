import Foundation

/// Signing in with Google or Strava from inside the app, and connecting an
/// account (Garmin) to the one signed in here. Sign in with Apple
/// (`AppleSignIn`) starts with `beginApple()` instead of steps 1 to 3 and
/// shares step 4.
///
/// Google refuses OAuth inside a WebView, and the sign-in browser keeps its
/// own cookies, so the sign-in runs in an ASWebAuthenticationSession and is
/// handed back:
///
/// 1. The site's in-app button links to /app_auth/google (or /strava);
///    `AppAuthRouteDecisionHandler` catches it and `AppAuthBrowser` calls `begin(_:)`.
/// 2. `begin` keeps a fresh verifier and gives the session
///    /app_auth/start?provider=…&challenge=…&platform=ios_https to open.
/// 3. After the provider, the site sends the session to
///    https://calcpace.app/app_auth/callback?ticket=…, the address Android's
///    App Link uses too. The session catches it before it loads and hands it
///    to the app that started it (`callback(from:rootURL:)`). iOS lets
///    a session wait on an https address only for an app the site's
///    apple-app-site-association names under webcredentials (and the app's
///    Associated Domains entitlement), so no other app can catch it, as a
///    custom scheme could (any app may name any scheme).
/// 4. `redeemLocation(ticket:)` points the WebView at /app_auth/redeem with
///    the ticket and the verifier, which signs the WebView in.
///
/// The ticket is bound to the challenge; only this app ever held the
/// verifier. A callback does not spend the verifier, as in the Android app
/// (AppAuth.kt), where any app can send one; the site burns every ticket on
/// first use, right or wrong. The verifier goes once a redeem lands somewhere
/// other than the sign-in page (`visitCompleted`), or when it expires.
///
/// Connecting an account takes the same trip: /app_auth/connect/garmin,
/// /app_auth/start?connect=garmin, a callback that says connect=garmin, and
/// /app_auth/connect/redeem. The session's browser may be signed in as
/// anyone, or no one: the site links the account signed in to this WebView.
/// What the trip was for is kept with the verifier, and only a callback for
/// that same thing is redeemed. Unlike Android, there is no keeping an
/// attempt alive past a bogus callback, nor ending it on a sign-out: only the
/// session's own browser can call back, once, and its sheet covers the app
/// until then.
///
/// Main thread only: the router and the session's completion call in on it.
final class AppAuth {
    static let shared = AppAuth(rootURL: AppDelegate.rootURL)

    static let providers: Set<String> = ["google", "strava"]

    /// What the browser is opened for.
    enum Trip: Equatable {
        case signIn(provider: String)
        case connect(account: String)
    }

    /// What the site's callback brings: a ticket, and the account it
    /// connects (nil for a sign-in's).
    struct Callback: Equatable {
        let ticket: String
        let connect: String?
    }

    /// Where on the site an iPhone's sign-in comes back. The site's
    /// apple-app-site-association leaves it out of the universal links: only
    /// the web authentication session ever catches it.
    static let callbackPath = "/app_auth/callback"

    // As long as the site keeps the challenge bound to the provider's state
    // (AppAuthHandoff::BOUND_TTL: a Strava sign-up can sit on the finish
    // screen for a while).
    static let ttl: TimeInterval = 30 * 60

    // The site's AppAuthTicket::TOKEN_FORMAT: 32 random bytes, base64url.
    private static let ticketFormat = try! NSRegularExpression(pattern: "^[A-Za-z0-9_-]{43}\\z")

    private static let verifierKey = "appAuth.verifier"
    private static let startedAtKey = "appAuth.startedAt"
    // The account being connected; absent for a sign-in.
    private static let connectKey = "appAuth.connect"

    let rootURL: URL
    private let defaults: UserDefaults
    private let now: () -> Date

    // The one redeem URL the WebView may load, set just before routing to it.
    // A redeem link arriving any other way is refused by the route handler.
    private var expectedRedeem: URL?

    // A redeem was sent and its outcome is not known yet.
    private var redeemInFlight = false

    init(rootURL: URL, defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.rootURL = rootURL
        self.defaults = defaults
        self.now = now
    }

    /// The page that starts `trip`, for the web authentication session to
    /// open, with a fresh verifier kept for it. Nil for a sign-in with
    /// anything but Google and Strava, or an account that can't be connected.
    func begin(_ trip: Trip) -> URL? {
        let item: URLQueryItem
        let connect: String?
        switch trip {
        case .signIn(let provider):
            guard Self.providers.contains(provider) else { return nil }
            item = URLQueryItem(name: "provider", value: provider)
            connect = nil
        case .connect(let account):
            guard AppAuthPaths.isConnectable(account) else { return nil }
            item = URLQueryItem(name: "connect", value: account)
            connect = account
        }
        guard let verifier = Pkce.newVerifier() else { return nil }

        var components = URLComponents(url: rootURL, resolvingAgainstBaseURL: false)
        components?.path = "/app_auth/start"
        components?.query = nil
        components?.fragment = nil
        components?.queryItems = [
            item,
            URLQueryItem(name: "challenge", value: Pkce.challenge(for: verifier)),
            // ios_https: end on the https callback. Plain "ios" was the first
            // TestFlight build, which waited on a scheme of its own.
            URLQueryItem(name: "platform", value: "ios_https")
        ]
        guard let start = components?.url else { return nil }

        keep(verifier, connect: connect)
        return start
    }

    /// Sign in with Apple's start (`AppleSignIn`): a fresh verifier kept as
    /// for the other two, and its challenge, which goes to Apple as the
    /// request's nonce and to the site with the identity token. The site
    /// checks the token's nonce against it and binds the ticket to it, so
    /// the rest (`redeemLocation`) is the same.
    func beginApple() -> String? {
        guard let verifier = Pkce.newVerifier() else { return nil }
        keep(verifier, connect: nil)
        return Pkce.challenge(for: verifier)
    }

    /// The site's callback, or nil for anything that isn't exactly
    /// https://calcpace.app/app_auth/callback?ticket=<ticket> (the root's
    /// scheme and host, no port, user or locale), with &connect=<account>
    /// when it connects one.
    static func callback(from url: URL, rootURL: URL) -> Callback? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let rootScheme = rootURL.scheme, let rootHost = rootURL.host,
              components.scheme?.lowercased() == rootScheme.lowercased(),
              components.host?.lowercased() == rootHost.lowercased(),
              components.percentEncodedPath == callbackPath,
              components.user == nil, components.password == nil, components.port == rootURL.port,
              let tickets = components.queryItems?.filter({ $0.name == "ticket" }),
              tickets.count == 1,
              let ticket = tickets[0].value,
              isTicket(ticket)
        else { return nil }

        let connects = components.queryItems?.filter { $0.name == "connect" } ?? []
        guard let connect = connects.first else { return Callback(ticket: ticket, connect: nil) }
        guard connects.count == 1, let account = connect.value, AppAuthPaths.isConnectable(account) else { return nil }
        return Callback(ticket: ticket, connect: account)
    }

    static func isTicket(_ ticket: String) -> Bool {
        ticketFormat.firstMatch(in: ticket, range: NSRange(ticket.startIndex ..< ticket.endIndex, in: ticket)) != nil
    }

    /// The WebView location that completes the sign-in, or the connection of
    /// the account `connect`, or nil when nothing of ours like it is waiting
    /// (none started, it expired, or it was for something else). It is the
    /// one redeem the route handler lets through (`takeExpectedRedeem`).
    func redeemLocation(ticket: String, connect: String? = nil) -> URL? {
        guard Self.isTicket(ticket), let verifier = freshVerifier(),
              connect == defaults.string(forKey: Self.connectKey)
        else { return nil }

        var components = URLComponents(url: rootURL, resolvingAgainstBaseURL: false)
        components?.path = connect == nil ? "/app_auth/redeem" : "/app_auth/connect/redeem"
        components?.query = nil
        components?.fragment = nil
        components?.queryItems = [
            URLQueryItem(name: "ticket", value: ticket),
            URLQueryItem(name: "verifier", value: verifier)
        ]
        guard let redeem = components?.url else { return nil }

        expectedRedeem = redeem
        redeemInFlight = true
        return redeem
    }

    /// The redeem of what the web authentication session came back with.
    func redeemLocation(answering callback: Callback) -> URL? {
        redeemLocation(ticket: callback.ticket, connect: callback.connect)
    }

    /// True once for the URL `redeemLocation` just built.
    func takeExpectedRedeem(_ location: URL) -> Bool {
        guard let expected = expectedRedeem, expected.absoluteString == location.absoluteString else { return false }
        expectedRedeem = nil
        return true
    }

    /// Every finished visit passes here. The first one after a redeem that
    /// is no longer under app_auth tells how it went: the site sends a failed
    /// redeem to the sign-in page and a good one anywhere else. Only a good
    /// one spends the verifier. A connection ends on the account's page,
    /// linked or refused: either way it is over, and another starts afresh.
    func visitCompleted(_ location: URL) {
        guard redeemInFlight, let succeeded = AppAuthPaths.redeemSucceeded(location.absoluteString) else { return }

        redeemInFlight = false
        if succeeded { clear() }
    }

    /// A visit that failed (SceneDelegate's visitableDidFailRequest): a
    /// redeem that never got an answer keeps the verifier, and the next
    /// visit is not taken for its outcome.
    func visitFailed() {
        redeemInFlight = false
    }

    // MARK: Private

    private func keep(_ verifier: String, connect: String?) {
        // A new sign-in: whatever an earlier one left half done is over.
        expectedRedeem = nil
        redeemInFlight = false
        // In UserDefaults only because it is the simplest store: the
        // sign-in, and with it the ticket, lives in this process
        // (AppAuthBrowser, AppleSignIn), so a relaunched app never gets to
        // use it. The TTL, a good redeem or the next sign-in clears it.
        defaults.set(verifier, forKey: Self.verifierKey)
        defaults.set(now().timeIntervalSince1970, forKey: Self.startedAtKey)
        defaults.set(connect, forKey: Self.connectKey)
    }

    private func freshVerifier() -> String? {
        let startedAt = defaults.double(forKey: Self.startedAtKey)
        let age = now().timeIntervalSince1970 - startedAt
        guard startedAt > 0, age >= 0, age <= Self.ttl else {
            clear()
            return nil
        }
        return defaults.string(forKey: Self.verifierKey)
    }

    private func clear() {
        defaults.removeObject(forKey: Self.verifierKey)
        defaults.removeObject(forKey: Self.startedAtKey)
        defaults.removeObject(forKey: Self.connectKey)
    }
}
