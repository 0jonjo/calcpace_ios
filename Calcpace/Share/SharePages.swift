import Foundation

/// Where the share bridge components may be driven from, so that a message
/// sent while the WebView shows any other page is ignored rather than allowed
/// to write files and open the share sheet:
///
/// - "share-image": a run's page (/activities/<id>, in any locale), where the
///   share dialog lives.
/// - "share-public-image": the calculator's page (/calculator, in any
///   locale), where the age grade's picture is offered.
/// - "share-page-image" (1.1.2): a run's breakdown, the Performance tab, a
///   typed time's breakdown — the redesigned site's pictures of a reading.
///
/// The Android app's rules (SharePages.kt), and the same caveat: only the main
/// frame's URL is checked. A signed-out page may carry an ad's frame (the
/// calculator, a public /result), which could at worst open the share sheet
/// with a picture of its own making; the athlete still chooses where it goes.
///
/// A plain prefix match on the root URL plus a path pattern, no URL parser:
/// anything unusual (an encoded character, a doubled slash, another route
/// under the page) fails closed.
enum SharePages {
    static let locales = "en|pt-BR|es|de|fr|ja|it|nl|ko|sv|pl|no|zh-TW|hu|cs|ru"

    private static let runPath = try! NSRegularExpression(pattern: "^(?:/(?:\(locales)))?/activities/[0-9]+/?$")
    private static let calculatorPath = try! NSRegularExpression(pattern: "^(?:/(?:\(locales)))?/calculator/?$")
    /// The redesigned site's pictures of a reading (1.1.2): a run's breakdown,
    /// the Performance tab, a typed time's breakdown.
    private static let readingPath = try! NSRegularExpression(
        pattern: "^(?:/(?:\(locales)))?/(?:activities/[0-9]+/breakdown|zones|result/(?:5k|10k|half-marathon|marathon)/[0-9]{1,3}(?:-[0-9]{1,3}){1,2})/?$")

    static func isRunPage(_ location: URL?, rootURL: URL) -> Bool {
        matches(runPath, location, rootURL: rootURL)
    }

    static func isCalculatorPage(_ location: URL?, rootURL: URL) -> Bool {
        matches(calculatorPath, location, rootURL: rootURL)
    }

    static func isReadingPage(_ location: URL?, rootURL: URL) -> Bool {
        matches(readingPath, location, rootURL: rootURL)
    }

    private static func matches(_ pattern: NSRegularExpression, _ location: URL?, rootURL: URL) -> Bool {
        let base = rootURL.absoluteString.hasSuffix("/") ? String(rootURL.absoluteString.dropLast()) : rootURL.absoluteString
        guard let location = location?.absoluteString, location.hasPrefix(base) else { return false }

        var path = Substring(location.dropFirst(base.count))
        if let end = path.firstIndex(where: { $0 == "#" || $0 == "?" }) { path = path[..<end] }
        let candidate = String(path)
        let range = NSRange(candidate.startIndex ..< candidate.endIndex, in: candidate)
        return pattern.firstMatch(in: candidate, range: range) != nil
    }
}
