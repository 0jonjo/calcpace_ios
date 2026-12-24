@testable import Calcpace
import XCTest

final class PkceTests: XCTestCase {
    func testChallengeMatchesRfc7636AppendixB() {
        XCTAssertEqual(Pkce.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    func testVerifierIs43UrlSafeCharacters() throws {
        let verifier = try XCTUnwrap(Pkce.newVerifier())
        XCTAssertEqual(verifier.count, 43)
        XCTAssertNil(verifier.range(of: "[^A-Za-z0-9_-]", options: .regularExpression))
        XCTAssertEqual(Pkce.challenge(for: verifier).count, 43)
    }

    func testVerifiersDoNotRepeat() {
        XCTAssertNotEqual(Pkce.newVerifier(), Pkce.newVerifier())
    }
}

// The Android app's cases (AppAuthPathTest.kt), on the same rules.
final class AppAuthPathsTests: XCTestCase {
    private let site = "https://calcpace.app"
    private let host = "calcpace.app"

    func testSignInButtonsMatchWithOrWithoutLocale() {
        XCTAssertEqual(AppAuthPaths.provider(of: "\(site)/app_auth/google"), "google")
        XCTAssertEqual(AppAuthPaths.provider(of: "\(site)/pt-BR/app_auth/strava"), "strava")
        XCTAssertEqual(AppAuthPaths.provider(of: "\(site)/de/app_auth/google"), "google")
        XCTAssertEqual(AppAuthPaths.provider(of: "\(site)/app_auth/apple"), "apple")
        XCTAssertEqual(AppAuthPaths.provider(of: "\(site)/ja/app_auth/apple"), "apple")
        XCTAssertNil(AppAuthPaths.provider(of: "\(site)/app_auth/apple/"))
        XCTAssertNil(AppAuthPaths.provider(of: "\(site)/app_auth/Apple"))
        XCTAssertNil(AppAuthPaths.provider(of: "\(site)/app_auth/facebook"))
        XCTAssertNil(AppAuthPaths.provider(of: "\(site)/xx/app_auth/google"))
    }

    func testConnectButtonsMatchWithOrWithoutLocale() {
        XCTAssertEqual(AppAuthPaths.connection(of: "\(site)/app_auth/connect/garmin"), "garmin")
        XCTAssertEqual(AppAuthPaths.connection(of: "\(site)/pt-BR/app_auth/connect/strava"), "strava")
        for path in ["/app_auth/garmin", "/app_auth/connect/google", "/app_auth/connect/apple", "/app_auth/connect/garmin/", "/app_auth/connect",
                     "//app_auth/connect/garmin", "/app_auth/connect/redeem", "/app_auth/connect/garmin%0a", "/xx/app_auth/connect/garmin"] {
            XCTAssertNil(AppAuthPaths.connection(of: site + path), path)
        }
        XCTAssertNil(AppAuthPaths.connection(of: "\(site)/app_auth/strava"), "a sign-in button is not a connection")
        XCTAssertNil(AppAuthPaths.provider(of: "\(site)/app_auth/connect/strava"), "nor the other way round")
    }

    // Unguarded, a link to it on any page would connect someone else's Garmin.
    func testTheConnectionRedeemIsGuardedLikeTheSignIns() {
        XCTAssertTrue(AppAuthPaths.isRedeem("\(site)/app_auth/connect/redeem?ticket=a&verifier=b"))
        XCTAssertTrue(AppAuthPaths.isRedeem("\(site)/de/app_auth/connect/redeem"))
        for path in ["/app_auth/connect//redeem", "/app_auth/connect/redeem/", "/app_auth/connect/connect/redeem", "/connect/redeem"] {
            XCTAssertFalse(AppAuthPaths.isRedeem(site + path), path)
        }
        for path in ["/app_auth/connect/redeem", "/app_auth/connect/garmin", "/app_auth/connect%2Fredeem", "//app_auth/connect/redeem"] {
            XCTAssertTrue(AppAuthPaths.isGuarded(site + path + "?ticket=a", host: host), path)
        }
        XCTAssertNil(AppAuthPaths.redeemSucceeded("\(site)/app_auth/connect/redeem?ticket=a"))
        XCTAssertEqual(AppAuthPaths.redeemSucceeded("\(site)/settings/garmin"), true)
    }

    func testOnlyTheExactRedeemAndCallbackPathsCount() {
        XCTAssertTrue(AppAuthPaths.isRedeem("\(site)/app_auth/redeem?ticket=a&verifier=b"))
        XCTAssertTrue(AppAuthPaths.isRedeem("\(site)/es/app_auth/redeem"))
        XCTAssertTrue(AppAuthPaths.isCallback("\(site)/app_auth/callback?ticket=a"))
        for path in ["//app_auth/redeem", "/en//app_auth/redeem", "/app_auth//redeem", "/app_auth/redeem/", "/./app_auth/redeem"] {
            XCTAssertFalse(AppAuthPaths.isRedeem(site + path), path)
        }
        XCTAssertFalse(AppAuthPaths.isCallback("\(site)//app_auth/callback?ticket=a"))
    }

    // Where the app sends a Sign in with Apple that got no ticket: the one
    // spelling it builds, nothing that could carry anything more.
    func testOnlyTheExactFailedPathCounts() {
        XCTAssertTrue(AppAuthPaths.isFailed("\(site)/app_auth/failed"))
        XCTAssertTrue(AppAuthPaths.isGuarded("\(site)/app_auth/failed", host: host))
        for path in ["/app_auth/failed?", "/app_auth/failed?ticket=a", "/app_auth/failed#x", "/app_auth/failed/",
                     "/pt-BR/app_auth/failed", "//app_auth/failed", "/./app_auth/failed", "/app_auth/%66ailed",
                     "/APP_AUTH/failed", "/app_auth/failed%0a", "/app_auth/failedx", "/app_auth/redeem"] {
            XCTAssertFalse(AppAuthPaths.isFailed(site + path), path)
        }
    }

    // Rails collapses "//", the WebView resolves "/./" and "%2e", so every
    // spelling of an app_auth path has to be guarded.
    func testEverySpellingOfAnAppAuthPathIsGuarded() {
        for path in ["/app_auth/redeem", "//app_auth/redeem", "/en//app_auth/redeem", "/app_auth//redeem",
                     "/./app_auth/redeem", "/x/../app_auth/redeem", "/%2e/app_auth/redeem", "/%61pp_auth/redeem",
                     "/APP_AUTH/redeem", "/app_auth/start", "/app_auth/callback", "/pt-BR/app_auth/google"] {
            XCTAssertTrue(AppAuthPaths.isGuarded(site + path + "?ticket=a&verifier=b", host: host), path)
        }
    }

    // What a strict URL parser refuses and a WebView follows. A guard that
    // gives up on what it can't parse would wave them through.
    func testUrlsAStrictParserCannotReadAreStillGuarded() {
        for suffix in ["#%zz", "#|", "&x=|", "&x={}", "&x=%", "#^"] {
            XCTAssertTrue(AppAuthPaths.isGuarded("\(site)/app_auth/redeem?ticket=a&verifier=b\(suffix)", host: host), suffix)
        }
        XCTAssertTrue(AppAuthPaths.isRedeem("\(site)/app_auth/redeem?ticket=a&verifier=b#%zz"))
        XCTAssertTrue(AppAuthPaths.isGuarded("not a url at all", host: host))
        XCTAssertTrue(AppAuthPaths.isGuarded("\(site)/%zz%61pp_auth/redeem", host: host))
        XCTAssertTrue(AppAuthPaths.isGuarded("", host: host))
    }

    // WebKit resolves dot segments before it decodes "%2F" or drops empty
    // segments, and this cleanup doesn't: any path the two could read apart
    // is guarded outright, app_auth in sight or not.
    func testPathsThatCouldBeReadTwoWaysAreGuarded() {
        for path in ["/x/..//app_auth/redeem", "/app_auth%2Fredeem", "/app_auth%2fredeem", "/a/%2e%2e/app_auth/redeem",
                     "/app_auth/x%2F..%2Fredeem", "/x/%2E/app_auth/redeem", "/x/.%2e/app_auth/redeem", "/x/%2e./y",
                     "/a/..", "/./", "/pt-BR//activities", "/a%5Cb", "/a%5cb", "/a/b/.", "//"] {
            XCTAssertTrue(AppAuthPaths.isGuarded(site + path, host: host), path)
        }
        XCTAssertFalse(AppAuthPaths.isGuarded("\(site)/activities/", host: host))
        XCTAssertFalse(AppAuthPaths.isGuarded("https://evil.example//app_auth/redeem", host: host))
        XCTAssertFalse(AppAuthPaths.isGuarded("\(site)/a/...b/c..d/.e?x=//&y=%2F#..", host: host), "dots inside a segment, a query or a fragment are fine")
    }

    // Failing closed must not swallow the site's mailto: and tel: links,
    // which belong to the system's mail and phone apps.
    func testOtherSchemesAreNotTheGuardsBusiness() {
        for url in ["mailto:contact@calcpace.app", "tel:+5584999999999", "sms:123", "geo:0,0", "about:blank"] {
            XCTAssertFalse(AppAuthPaths.isGuarded(url, host: host), url)
        }
    }

    // Browsers read "\" as "/" and drop tab/CR/LF before requesting; the
    // guard must see the same host and path.
    func testRawStringsAreReadTheWayBrowsersReadThem() {
        for url in ["https://calcpace.app\\app_auth\\redeem",
                    "https://calcpace.app\\@evil.example/../app_auth/redeem",
                    "https://calcpace.app/app_\nauth/redeem",
                    "https://calcpace.app/app_\tauth/redeem",
                    "  https://calcpace.app/app_auth/redeem  ",
                    "https://calcpace.app./app_auth/redeem",
                    "HTTPS://CALCPACE.APP/APP_AUTH/REDEEM"] {
            XCTAssertTrue(AppAuthPaths.isGuarded(url, host: host), url)
        }
    }

    func testMalformedEscapesDoNotCrashOrDecodeWrongly() {
        XCTAssertFalse(AppAuthPaths.isGuarded("\(site)/%+1app/%-1", host: host))
        XCTAssertTrue(AppAuthPaths.isGuarded("\(site)/%41PP_AUTH/redeem", host: host))
        XCTAssertFalse(AppAuthPaths.isGuarded("\(site)/news/100%", host: host))
        XCTAssertFalse(AppAuthPaths.isGuarded("\(site)/news/%ff%fe", host: host))
    }

    func testARedeemIsJudgedByWhereItLands() {
        XCTAssertNil(AppAuthPaths.redeemSucceeded("\(site)/app_auth/redeem?ticket=a"))
        XCTAssertEqual(AppAuthPaths.redeemSucceeded("\(site)/pt-BR/session/new"), false)
        XCTAssertEqual(AppAuthPaths.redeemSucceeded("\(site)/session/new"), false)
        XCTAssertEqual(AppAuthPaths.redeemSucceeded("\(site)/"), true)
        XCTAssertEqual(AppAuthPaths.redeemSucceeded("\(site)/profile/new"), true)
        XCTAssertEqual(AppAuthPaths.redeemSucceeded("\(site)/pt-BR/activities"), true)
    }

    func testGuardingIsByHostAloneSoNoSchemeOrPortSlipsPast() {
        XCTAssertTrue(AppAuthPaths.isGuarded("http://calcpace.app/app_auth/redeem", host: host))
        XCTAssertTrue(AppAuthPaths.isGuarded("https://calcpace.app:443/app_auth/redeem", host: host))
        XCTAssertTrue(AppAuthPaths.isGuarded("https://user@CALCPACE.app/app_auth/redeem", host: host))
        XCTAssertFalse(AppAuthPaths.isGuarded("https://evil.example/app_auth/redeem", host: host))
    }

    func testOrdinaryPagesAreNotGuarded() {
        for path in ["/", "/pt-BR", "/auth/google", "/authors", "/pt-BR/race-calendar"] {
            XCTAssertFalse(AppAuthPaths.isGuarded(site + path, host: host), path)
        }
    }

    func testProviderStepsAreRecognisedHoweverSpelled() {
        XCTAssertTrue(AppAuthPaths.isProviderStep("\(site)/auth/google/callback"))
        XCTAssertTrue(AppAuthPaths.isProviderStep("\(site)/en/auth/strava/callback"))
        XCTAssertTrue(AppAuthPaths.isProviderStep("\(site)//en//auth/strava/callback"))
        XCTAssertFalse(AppAuthPaths.isProviderStep("\(site)/authors"))
    }

    // What the route handler is handed: a Foundation URL, whatever it made
    // of the string.
    func testFoundationUrlsAreGuardedToo() throws {
        for path in ["/app_auth/redeem?ticket=a", "//app_auth/redeem", "/%61pp_auth/redeem", "/app_auth/redeem#%7C"] {
            let url = try XCTUnwrap(URL(string: site + path), path)
            XCTAssertTrue(AppAuthPaths.isGuarded(url.absoluteString, host: url.host), path)
        }
    }
}

final class AppAuthTests: XCTestCase {
    private let root = URL(string: "https://calcpace.app")!
    private let ticket = "t3xOHP60nCIs5golfu10UwzzY8aZSDSkcCQ7n4nnUl4"
    private var defaults: UserDefaults!
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private var auth: AppAuth!

    override func setUp() {
        defaults = UserDefaults(suiteName: "AppAuthTests")!
        defaults.removePersistentDomain(forName: "AppAuthTests")
        auth = AppAuth(rootURL: root, defaults: defaults) { [unowned self] in self.clock }
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: "AppAuthTests")
    }

    private func query(_ url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
    }

    private func callbackTicket(_ url: String) -> String? {
        guard let callback = URL(string: url) else { return nil }
        return AppAuth.callback(from: callback, rootURL: URL(string: "https://calcpace.app")!)?.ticket
    }

    private func verifier(of redeem: URL) -> String {
        query(redeem)["verifier"] ?? ""
    }

    func testBeginOpensTheStartPageWithAChallengeForIos() throws {
        let start = try XCTUnwrap(auth.begin(.signIn(provider: "strava")))
        XCTAssertEqual(start.scheme, "https")
        XCTAssertEqual(start.host, "calcpace.app")
        XCTAssertEqual(start.path, "/app_auth/start")
        let items = query(start)
        XCTAssertEqual(items["provider"], "strava")
        XCTAssertEqual(items["platform"], "ios_https")
        XCTAssertEqual(items["challenge"]?.count, 43)

        // The challenge is the verifier's, which only the redeem reveals.
        let redeem = try XCTUnwrap(auth.redeemLocation(ticket: ticket))
        XCTAssertEqual(Pkce.challenge(for: verifier(of: redeem)), items["challenge"])
    }

    func testOnlyGoogleAndStrava() {
        XCTAssertNotNil(auth.begin(.signIn(provider: "google")))
        XCTAssertNil(auth.begin(.signIn(provider: "facebook")))
        XCTAssertNil(auth.begin(.signIn(provider: "")))
        XCTAssertNil(auth.begin(.signIn(provider: "Google")))
    }

    func testAppleHasNoStartPage() {
        XCTAssertNil(auth.begin(.signIn(provider: "apple")))
    }

    // Sign in with Apple: the challenge is the nonce Apple signs into the
    // token, and the redeem that follows reveals its verifier as usual.
    func testBeginAppleKeepsAVerifierForTheRedeem() throws {
        let challenge = try XCTUnwrap(auth.beginApple())
        XCTAssertEqual(challenge.count, 43)
        XCTAssertNil(challenge.range(of: "[^A-Za-z0-9_-]", options: .regularExpression))
        let redeem = try XCTUnwrap(auth.redeemLocation(ticket: ticket))
        XCTAssertEqual(Pkce.challenge(for: verifier(of: redeem)), challenge)
    }

    func testBeginAppleStartsOverLikeAnyOtherSignIn() throws {
        XCTAssertNotNil(auth.begin(.signIn(provider: "google")))
        let redeem = try XCTUnwrap(auth.redeemLocation(ticket: ticket))
        let challenge = try XCTUnwrap(auth.beginApple())
        XCTAssertNotEqual(auth.beginApple(), challenge, "each gets its own")
        XCTAssertFalse(auth.takeExpectedRedeem(redeem), "the last sign-in's redeem is forgotten")
    }

    func testBeginAppleExpiresLikeTheOthers() {
        XCTAssertNotNil(auth.beginApple())
        clock += 30 * 60 + 1
        XCTAssertNil(auth.redeemLocation(ticket: ticket))
    }

    func testEachSignInGetsItsOwnVerifier() throws {
        let first = try XCTUnwrap(auth.begin(.signIn(provider: "google")))
        let second = try XCTUnwrap(auth.begin(.signIn(provider: "google")))
        XCTAssertNotEqual(query(first)["challenge"], query(second)["challenge"])
        let redeem = try XCTUnwrap(auth.redeemLocation(ticket: ticket))
        XCTAssertEqual(Pkce.challenge(for: verifier(of: redeem)), query(second)["challenge"])
    }

    func testTheCallbackIsTheSitesExactAddress() {
        XCTAssertEqual(callbackTicket("https://calcpace.app/app_auth/callback?ticket=\(ticket)"), ticket)
        XCTAssertEqual(callbackTicket("HTTPS://CALCPACE.APP/app_auth/callback?ticket=\(ticket)"), ticket)
    }

    func testAnythingElseHasNoTicket() {
        for url in [
            "https://calcpace.app/app_auth/callback",
            "https://calcpace.app/app_auth/callback?ticket=short",
            "https://calcpace.app/app_auth/callback?ticket=\(ticket)x",
            "https://calcpace.app/app_auth/callback?ticket=\(ticket)&ticket=\(ticket)",
            "https://calcpace.app/app_auth/callback?ticket=",
            "https://calcpace.app/app_auth/callback/?ticket=\(ticket)",
            "https://calcpace.app//app_auth/callback?ticket=\(ticket)",
            "https://calcpace.app/app_auth//callback?ticket=\(ticket)",
            "https://calcpace.app/app_auth/callbac%6B?ticket=\(ticket)",
            "https://calcpace.app/pt-BR/app_auth/callback?ticket=\(ticket)",
            "https://calcpace.app/app_auth/redeem?ticket=\(ticket)",
            "https://www.calcpace.app/app_auth/callback?ticket=\(ticket)",
            "https://calcpace.app.evil.example/app_auth/callback?ticket=\(ticket)",
            "https://user@calcpace.app/app_auth/callback?ticket=\(ticket)",
            "https://calcpace.app:8443/app_auth/callback?ticket=\(ticket)",
            "http://calcpace.app/app_auth/callback?ticket=\(ticket)",
            // The first TestFlight build's scheme: gone.
            "app.calcpace.ios://app_auth/callback?ticket=\(ticket)",
            "calcpace://app_auth/callback?ticket=\(ticket)"
        ] {
            XCTAssertNil(callbackTicket(url), url)
        }
    }

    func testARedeemNeedsASignInOfOurs() {
        XCTAssertNil(auth.redeemLocation(ticket: ticket))
        XCTAssertNotNil(auth.begin(.signIn(provider: "google")))
        XCTAssertNil(auth.redeemLocation(ticket: "short"))
        XCTAssertNil(auth.redeemLocation(ticket: "\(ticket)&verifier=x"))
    }

    func testTheRedeemCarriesTheTicketAndVerifier() throws {
        XCTAssertNotNil(auth.begin(.signIn(provider: "google")))
        let redeem = try XCTUnwrap(auth.redeemLocation(ticket: ticket))
        XCTAssertEqual(redeem.scheme, "https")
        XCTAssertEqual(redeem.host, "calcpace.app")
        XCTAssertEqual(redeem.path, "/app_auth/redeem")
        XCTAssertEqual(query(redeem)["ticket"], ticket)
        XCTAssertEqual(verifier(of: redeem).count, 43)
        XCTAssertTrue(AppAuthPaths.isRedeem(redeem.absoluteString))
    }

    // As long as the site keeps the challenge bound, and no longer.
    func testTheVerifierExpiresAfterThirtyMinutes() throws {
        XCTAssertNotNil(auth.begin(.signIn(provider: "strava")))
        clock += 30 * 60
        XCTAssertNotNil(auth.redeemLocation(ticket: ticket))

        XCTAssertNotNil(auth.begin(.signIn(provider: "strava")))
        clock += 30 * 60 + 1
        XCTAssertNil(auth.redeemLocation(ticket: ticket))
        clock -= 30 * 60
        XCTAssertNil(auth.redeemLocation(ticket: ticket), "an expired verifier is gone")
    }

    func testAClockThatWentBackIsNotFresh() {
        XCTAssertNotNil(auth.begin(.signIn(provider: "strava")))
        clock -= 60
        XCTAssertNil(auth.redeemLocation(ticket: ticket))
    }

    // A sign-in started over forgets the redeem the last one built and was
    // waiting on.
    func testANewSignInForgetsTheLastOnesRedeem() throws {
        XCTAssertNotNil(auth.begin(.signIn(provider: "google")))
        let redeem = try XCTUnwrap(auth.redeemLocation(ticket: ticket))
        XCTAssertNotNil(auth.begin(.signIn(provider: "strava")))
        XCTAssertFalse(auth.takeExpectedRedeem(redeem))

        auth.visitCompleted(URL(string: "https://calcpace.app/")!)
        XCTAssertNotNil(auth.redeemLocation(ticket: ticket), "nothing was in flight to judge")
    }

    func testAFailedVisitEndsTheRedeemAndKeepsTheVerifier() {
        XCTAssertNotNil(auth.begin(.signIn(provider: "google")))
        XCTAssertNotNil(auth.redeemLocation(ticket: ticket))
        auth.visitFailed()
        auth.visitCompleted(URL(string: "https://calcpace.app/")!)
        XCTAssertNotNil(auth.redeemLocation(ticket: ticket), "the landing after a failure isn't the redeem's")
    }

    func testTheExpectedRedeemIsTakenOnceAndExactly() throws {
        XCTAssertNotNil(auth.begin(.signIn(provider: "google")))
        let redeem = try XCTUnwrap(auth.redeemLocation(ticket: ticket))
        XCTAssertFalse(auth.takeExpectedRedeem(URL(string: redeem.absoluteString + "&x=1")!))
        XCTAssertFalse(auth.takeExpectedRedeem(URL(string: "https://calcpace.app/app_auth/redeem?ticket=\(ticket)&verifier=x")!))
        XCTAssertTrue(auth.takeExpectedRedeem(redeem))
        XCTAssertFalse(auth.takeExpectedRedeem(redeem), "once")
    }

    func testNoRedeemIsExpectedBeforeOneIsBuilt() {
        XCTAssertFalse(auth.takeExpectedRedeem(URL(string: "https://calcpace.app/app_auth/redeem?ticket=\(ticket)&verifier=x")!))
        XCTAssertNotNil(auth.begin(.signIn(provider: "google")))
        XCTAssertFalse(auth.takeExpectedRedeem(URL(string: "https://calcpace.app/app_auth/redeem?ticket=\(ticket)&verifier=x")!))
    }

    // A bogus callback must not wipe the verifier before the real one arrives.
    func testACallbackNeverSpendsTheVerifier() throws {
        XCTAssertNotNil(auth.begin(.signIn(provider: "google")))
        XCTAssertNil(callbackTicket("https://calcpace.app/app_auth/callback?ticket=bogus"))
        XCTAssertNotNil(callbackTicket("https://calcpace.app/app_auth/callback?ticket=\(ticket)"))
        XCTAssertNotNil(auth.redeemLocation(ticket: ticket))
        XCTAssertNotNil(auth.redeemLocation(ticket: ticket))
    }

    func testAGoodRedeemSpendsTheVerifier() {
        XCTAssertNotNil(auth.begin(.signIn(provider: "google")))
        XCTAssertNotNil(auth.redeemLocation(ticket: ticket))
        auth.visitCompleted(URL(string: "https://calcpace.app/app_auth/redeem?ticket=\(ticket)")!)
        XCTAssertNotNil(auth.redeemLocation(ticket: ticket), "still under app_auth: not judged yet")

        auth.visitCompleted(URL(string: "https://calcpace.app/pt-BR/activities")!)
        XCTAssertNil(auth.redeemLocation(ticket: ticket))
    }

    func testAFailedRedeemKeepsTheVerifier() {
        XCTAssertNotNil(auth.begin(.signIn(provider: "google")))
        XCTAssertNotNil(auth.redeemLocation(ticket: ticket))
        auth.visitCompleted(URL(string: "https://calcpace.app/session/new")!)
        XCTAssertNotNil(auth.redeemLocation(ticket: ticket))
    }

    // Only the first landing after a redeem counts; ordinary visits with no
    // redeem in flight leave the verifier alone.
    func testOnlyTheVisitAfterARedeemIsJudged() {
        XCTAssertNotNil(auth.begin(.signIn(provider: "google")))
        auth.visitCompleted(URL(string: "https://calcpace.app/")!)
        XCTAssertNotNil(auth.redeemLocation(ticket: ticket))

        auth.visitCompleted(URL(string: "https://calcpace.app/pt-BR/session/new")!)
        auth.visitCompleted(URL(string: "https://calcpace.app/")!)
        XCTAssertNotNil(auth.redeemLocation(ticket: ticket), "the failure was the judged visit")
    }

    // MARK: Connecting an account

    private func callback(_ url: String) -> AppAuth.Callback? {
        URL(string: url).flatMap { AppAuth.callback(from: $0, rootURL: root) }
    }

    func testAConnectionStartsAndRedeemsAtItsOwnAddresses() throws {
        let start = try XCTUnwrap(auth.begin(.connect(account: "garmin")))
        XCTAssertEqual(start.path, "/app_auth/start")
        let items = query(start)
        XCTAssertEqual(items["connect"], "garmin")
        XCTAssertNil(items["provider"])
        XCTAssertEqual(items["platform"], "ios_https")

        let redeem = try XCTUnwrap(auth.redeemLocation(ticket: ticket, connect: "garmin"))
        XCTAssertEqual(redeem.path, "/app_auth/connect/redeem")
        XCTAssertEqual(query(redeem)["ticket"], ticket)
        XCTAssertEqual(Pkce.challenge(for: verifier(of: redeem)), items["challenge"])
        XCTAssertTrue(auth.takeExpectedRedeem(redeem))
    }

    func testOnlyGarminAndStravaCanBeConnected() {
        XCTAssertNotNil(auth.begin(.connect(account: "strava")))
        for account in ["google", "apple", "Garmin", "", "garmin|strava"] {
            XCTAssertNil(auth.begin(.connect(account: account)), account)
        }
    }

    func testACallbackSaysWhatItConnects() {
        let base = "https://calcpace.app/app_auth/callback?ticket=\(ticket)"
        XCTAssertEqual(callback(base), AppAuth.Callback(ticket: ticket, connect: nil))
        XCTAssertEqual(callback("\(base)&connect=garmin"), AppAuth.Callback(ticket: ticket, connect: "garmin"))
        for suffix in ["&connect=", "&connect", "&connect=google", "&connect=garmin&connect=garmin", "&connect=garmin&connect=strava"] {
            XCTAssertNil(callback(base + suffix), suffix)
        }
    }

    // What the browser hands over, callback to redeem, for each kind of trip.
    func testACallbackIsRedeemedAsWhatItIsFor() throws {
        let base = "https://calcpace.app/app_auth/callback?ticket=\(ticket)"
        let connection = try XCTUnwrap(callback("\(base)&connect=garmin"))
        let signIn = try XCTUnwrap(callback(base))

        XCTAssertNotNil(auth.begin(.connect(account: "garmin")))
        XCTAssertNil(auth.redeemLocation(answering: signIn))
        XCTAssertEqual(auth.redeemLocation(answering: connection)?.path, "/app_auth/connect/redeem")

        XCTAssertNotNil(auth.begin(.signIn(provider: "google")))
        XCTAssertNil(auth.redeemLocation(answering: connection))
        XCTAssertEqual(auth.redeemLocation(answering: signIn)?.path, "/app_auth/redeem")
    }

    // A sign-in's ticket must never go to the connection's redeem, nor a
    // connection's sign anyone in.
    func testACallbackForSomethingElseIsNotRedeemed() {
        XCTAssertNotNil(auth.begin(.signIn(provider: "strava")))
        XCTAssertNil(auth.redeemLocation(ticket: ticket, connect: "strava"))

        XCTAssertNotNil(auth.begin(.connect(account: "garmin")))
        XCTAssertNil(auth.redeemLocation(ticket: ticket))
        XCTAssertNil(auth.redeemLocation(ticket: ticket, connect: "strava"))
        XCTAssertNotNil(auth.redeemLocation(ticket: ticket, connect: "garmin"))
    }

    func testASignInAfterAConnectionIsASignIn() {
        XCTAssertNotNil(auth.begin(.connect(account: "garmin")))
        XCTAssertNotNil(auth.beginApple())
        XCTAssertNil(auth.redeemLocation(ticket: ticket, connect: "garmin"))
        XCTAssertNotNil(auth.redeemLocation(ticket: ticket))
    }

    func testAConnectionIsOverOnceItLandsAndExpiresLikeASignIn() {
        XCTAssertNotNil(auth.begin(.connect(account: "garmin")))
        XCTAssertNotNil(auth.redeemLocation(ticket: ticket, connect: "garmin"))
        auth.visitCompleted(URL(string: "https://calcpace.app/settings/garmin")!)
        XCTAssertNil(auth.redeemLocation(ticket: ticket, connect: "garmin"))

        XCTAssertNotNil(auth.begin(.connect(account: "garmin")))
        clock += 30 * 60 + 1
        XCTAssertNil(auth.redeemLocation(ticket: ticket, connect: "garmin"))
    }
}
