import HotwireNative

/// The "account-connect" bridge component only says the build can connect a
/// Garmin account from inside the app (`AppAuth`); nothing on the site drives
/// it, and it handles no message.
///
/// Like "apple-sign-in", registering it puts its name in the page's user
/// agent, and the site draws the Connect button only with it. A build without
/// it keeps being told to connect in a browser.
final class AccountConnectComponent: BridgeComponent {
    override class var name: String { "account-connect" }

    // A message, should a page ever send one, is dropped.
    override func onReceive(message: Message) {}
}
