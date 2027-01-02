import Diagnosis
import Foundation

/// For trying things out. `--only-app id` leaves every other app out of the readings, so a test can never
/// ask one of the person's own apps to quit.
/// `--try kick`, `throw`, `keep`, `throw-keep` `force` or `force-now` then plays it without a mouse.
enum Trying {
    private static func value(_ flag: String) -> String? {
        let a = CommandLine.arguments
        return a.firstIndex(of: flag).flatMap { a.indices.contains($0 + 1) ? a[$0 + 1] : nil }
    }
    static let only = value("--only-app")
    static var act: String? {
        only != nil || Example.named(in: CommandLine.arguments) != nil ? value("--try") : nil
    }
    static func limit(_ m: Measurements) -> Measurements {
        guard let only else { return m }
        var m = m
        m.apps?.removeAll { $0.bundleID != only }
        return m
    }
}
