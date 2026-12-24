@testable import Calcpace
import HotwireNative
import UIKit
import XCTest

final class AppAuthRouteTests: XCTestCase {
    private let root = URL(string: "https://calcpace.app")!
    private let ticket = "t3xOHP60nCIs5golfu10UwzzY8aZSDSkcCQ7n4nnUl4"
    private var configuration: Navigator.Configuration { .init(name: "main", startLocation: root) }
    private var defaults: UserDefaults!
    private var auth: AppAuth!
    private var trips: [AppAuth.Trip] = []
    private var handler: AppAuthRouteDecisionHandler!
    private let navigator = StubNavigator()

    override func setUp() {
        defaults = UserDefaults(suiteName: "AppAuthRouteTests")!
        defaults.removePersistentDomain(forName: "AppAuthRouteTests")
        auth = AppAuth(rootURL: root, defaults: defaults)
        trips = []
        handler = AppAuthRouteDecisionHandler(auth: auth) { [unowned self] trip, _ in self.trips.append(trip) }
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: "AppAuthRouteTests")
    }

    private func proposal(_ url: URL) -> VisitProposal {
        VisitProposal(url: url, options: VisitOptions())
    }

    private func matches(_ url: String) -> Bool {
        handler.matches(proposal: proposal(URL(string: url)!), configuration: configuration)
    }

    private func decide(_ url: URL) -> Router.Decision {
        handler.handle(proposal: proposal(url), configuration: configuration, navigator: navigator)
    }

    private func decide(_ url: String) -> Router.Decision {
        decide(URL(string: url)!)
    }

    func testTheExpectedRedeemNavigatesOnceAndOnlyExactly() throws {
        XCTAssertNotNil(auth.begin(.signIn(provider: "google")))
        let redeem = try XCTUnwrap(auth.redeemLocation(ticket: ticket))
        XCTAssertTrue(matches(redeem.absoluteString))

        XCTAssertEqual(decide(redeem.absoluteString + "&x=1"), .cancel)
        XCTAssertEqual(decide("https://calcpace.app/app_auth/redeem?ticket=\(ticket)&verifier=x"), .cancel)
        XCTAssertEqual(decide(redeem), .navigate)
        XCTAssertEqual(decide(redeem), .cancel, "once")
    }

    func testARedeemNobodyBuiltIsCancelled() {
        XCTAssertEqual(decide("https://calcpace.app/app_auth/redeem?ticket=\(ticket)&verifier=x"), .cancel)
        XCTAssertEqual(decide("https://calcpace.app/pt-BR/app_auth/redeem?ticket=\(ticket)&verifier=x"), .cancel)
    }

    func testTheSignInButtonsOpenTheBrowserInstead() {
        XCTAssertTrue(matches("https://calcpace.app/app_auth/google"))
        XCTAssertEqual(decide("https://calcpace.app/app_auth/google"), .cancel)
        XCTAssertEqual(decide("https://calcpace.app/pt-BR/app_auth/strava"), .cancel)
        XCTAssertEqual(trips, [.signIn(provider: "google"), .signIn(provider: "strava")])
    }

    func testTheAppleButtonStartsSignInWithApple() {
        XCTAssertTrue(matches("https://calcpace.app/app_auth/apple"))
        XCTAssertEqual(decide("https://calcpace.app/app_auth/apple"), .cancel)
        XCTAssertEqual(decide("https://calcpace.app/pt-BR/app_auth/apple"), .cancel)
        XCTAssertEqual(trips, [.signIn(provider: "apple"), .signIn(provider: "apple")])
    }

    func testTheConnectButtonsOpenTheBrowserInstead() {
        XCTAssertTrue(matches("https://calcpace.app/app_auth/connect/garmin"))
        XCTAssertEqual(decide("https://calcpace.app/app_auth/connect/garmin"), .cancel)
        XCTAssertEqual(decide("https://calcpace.app/pt-BR/app_auth/connect/strava"), .cancel)
        XCTAssertEqual(trips, [.connect(account: "garmin"), .connect(account: "strava")])
    }

    func testAConnectionsRedeemLoadsOnlyWhenTheAppBuiltIt() throws {
        XCTAssertEqual(decide("https://calcpace.app/app_auth/connect/redeem?ticket=\(ticket)&verifier=x"), .cancel)
        XCTAssertNotNil(auth.begin(.connect(account: "garmin")))
        let redeem = try XCTUnwrap(auth.redeemLocation(ticket: ticket, connect: "garmin"))
        XCTAssertEqual(decide("https://calcpace.app/app_auth/connect/redeem?ticket=\(ticket)&verifier=x"), .cancel)
        XCTAssertEqual(decide(redeem), .navigate)
        XCTAssertEqual(decide(redeem), .cancel, "once")
    }

    func testTheFailedPageLoadsOnlyExactly() {
        XCTAssertTrue(matches("https://calcpace.app/app_auth/failed"))
        XCTAssertEqual(decide("https://calcpace.app/app_auth/failed"), .navigate)
        XCTAssertEqual(decide(AppleSignInExchange.failedLocation(rootURL: root)), .navigate, "what AppleSignIn routes to")
        for url in ["https://calcpace.app/app_auth/failed?ticket=\(ticket)", "https://calcpace.app/app_auth/failed#x",
                    "https://calcpace.app/en/app_auth/failed", "https://calcpace.app//app_auth/failed", "https://calcpace.app/app_auth/failed/",
                    "http://calcpace.app/app_auth/failed", "https://calcpace.app:8443/app_auth/failed"] {
            XCTAssertTrue(matches(url), url)
            XCTAssertEqual(decide(url), .cancel, url)
        }
        XCTAssertFalse(matches("https://evil.example/app_auth/failed"))
        XCTAssertEqual(trips, [])
    }

    func testEverythingElseUnderAppAuthIsCancelled() {
        for url in ["https://calcpace.app/app_auth/start?provider=google&challenge=x", "https://calcpace.app/app_auth/callback?ticket=\(ticket)",
                    "https://calcpace.app/app_auth/facebook", "https://calcpace.app/app_auth/connect/google", "https://calcpace.app//app_auth/connect/garmin", "http://calcpace.app/app_auth/connect/garmin",
                    "https://calcpace.app//app_auth/google", "https://calcpace.app//app_auth/apple", "https://calcpace.app/x/..//app_auth/redeem",
                    "http://calcpace.app/app_auth/google", "https://calcpace.app:8443/app_auth/google", "http://calcpace.app/app_auth/apple"] {
            XCTAssertTrue(matches(url), url)
            XCTAssertEqual(decide(url), .cancel, url)
        }
        XCTAssertEqual(trips, [], "only the exact button paths on the site open the browser")
    }

    func testOtherHostsAndOrdinaryPagesAreNotItsBusiness() {
        for url in ["https://evil.example/app_auth/redeem?ticket=\(ticket)&verifier=x", "https://evil.example/app_auth/google",
                    "https://calcpace.app/", "https://calcpace.app/pt-BR/activities", "https://calcpace.app/auth/google/callback",
                    "https://calcpace.app/auth/apple/finish", "https://calcpace.app/pt-BR/auth/apple/finish"] {
            XCTAssertFalse(matches(url), url)
        }
    }

    // A new Apple account's terms screen, where the redeem sends it: shown
    // and submitted in the WebView, so it must reach in-app navigation.
    func testTheAppleTermsScreenLoadsInTheWebView() {
        for url in ["https://calcpace.app/auth/apple/finish", "https://calcpace.app/pt-BR/auth/apple/finish",
                    "https://calcpace.app/auth/apple/finish?x=1"] {
            let proposal = proposal(URL(string: url)!)
            let first = AppDelegate.routeDecisionHandlers.first { $0.matches(proposal: proposal, configuration: configuration) }
            XCTAssertEqual(first?.name, "app-navigation", url)
        }
    }

    // First, before the CSV export, the recorder's /record and in-app
    // navigation can claim an app_auth URL.
    func testItIsTheFirstRouteHandler() {
        let handlers = AppDelegate.routeDecisionHandlers
        XCTAssertTrue(handlers.first is AppAuthRouteDecisionHandler)
        XCTAssertEqual(handlers.map(\.name).prefix(4), ["app-auth", "csv-export", "recorder", "app-navigation"])
    }
}

/// Enough of a Navigator for the route handler, which only hands it on to
/// the browser, stubbed here: nothing reads its screens.
private final class StubNavigator: Navigating {
    var rootViewController: UINavigationController { fatalError("not used") }
    var modalRootViewController: UINavigationController { fatalError("not used") }
    var activeNavigationController: UINavigationController { fatalError("not used") }

    func pop(animated: Bool) {}
    func clearAll(animated: Bool) {}
    func reload() {}
    func route(_ url: URL, options: VisitOptions?, parameters: [String: Any]?) {}
    func route(_ proposal: VisitProposal) {}
}
