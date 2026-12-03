import Foundation

/// The body of POST /health_connect/reads (HealthConnect::ReadReport on the
/// server): told after every read of Apple Health, a run found or not. An
/// empty read sends no upload, and without this the server could not tell
/// "read, nothing there" from "never read". Runs and walks only, as the
/// privacy page says: another sport is neither counted nor named. Of a
/// failure, only its domain and code. Free of HealthKit types so it is unit
/// tested.
struct ReadReport: Encodable, Equatable {
    let outcome: String
    let scope: String?
    let error: String?
    let appVersion: String
    let permissions: [String: Bool]?
    let sessions: [String: Int]?
    let origins: [String]?

    private enum CodingKeys: String, CodingKey {
        case outcome, scope, error, permissions, sessions, origins
        case appVersion = "app_version"
    }

    struct Workout {
        let kind: WorkoutFacts.Kind
        let origin: String
    }

    /// `requested`: whether the HealthKit sheet was answered. HealthKit never
    /// says what it allows an app to read, so that is all iOS can tell.
    static func read(scope: String, workouts: [Workout], requested: Bool?, appVersion: String) -> ReadReport {
        let runs = workouts.filter { $0.kind == .running }
        let walks = workouts.filter { $0.kind == .walking }
        return ReadReport(
            outcome: "ok", scope: scope, error: nil, appVersion: appVersion,
            permissions: requested.map { ["requested": $0] },
            sessions: ["running": runs.count, "walking": walks.count],
            origins: Array(Set((runs + walks).map { app($0.origin) })).sorted()
        )
    }

    /// Apple's own apps write as "com.apple.health.<a device's UUID>": the
    /// app is what is said, never which device.
    static func app(_ origin: String) -> String {
        origin.hasPrefix("com.apple.health.") ? "com.apple.health" : origin
    }

    /// "com.apple.healthkit:6" (the phone locked, Apple Health encrypted):
    /// never the message, which could carry anything.
    static func failed(_ error: Error, appVersion: String) -> ReadReport {
        let error = error as NSError
        return ReadReport(
            outcome: "error", scope: nil, error: String("\(error.domain):\(error.code)".prefix(80)), appVersion: appVersion,
            permissions: nil, sessions: nil, origins: nil
        )
    }

    static func encode(_ report: ReadReport) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(report)
    }

    /// "1.1.4 (13)", as the user agent says it.
    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String
        return build.map { "\(version) (\($0))" } ?? version
    }
}
