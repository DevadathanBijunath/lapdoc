import Foundation

/// Numbers and times the way a person would say them.
extension Diagnoser {
    static let KB = 1_000.0
    static let MB = 1_000_000.0
    static let GB = 1_000_000_000.0
    static let GiB = 1_073_741_824.0

    /// Memory, as macOS counts it.
    static func gib(_ bytes: Double) -> String { short(bytes / GiB) + " GB" }
    /// Disks, as Finder counts them.
    static func gb(_ bytes: Double) -> String { short(bytes / GB) + " GB" }
    static func mb(_ bytes: Double) -> String { "\(Int((bytes / MB).rounded())) MB" }
    static func percent(_ share: Double) -> String { "\(Int((share * 100).rounded()))%" }

    /// One decimal for small numbers, none for 20 and above.
    static func short(_ value: Double) -> String {
        let tenths = (value * 10).rounded() / 10
        let isWhole = tenths == tenths.rounded()
        return tenths >= 20 || isWhole ? "\(Int(tenths.rounded()))" : String(format: "%.1f", tenths)
    }

    /// "12 minutes", "5 hours" or "3 days".
    static func time(_ seconds: Double) -> String {
        if seconds < 90 * 60 { return "\(Int((seconds / 60).rounded())) minutes" }
        if seconds < 36 * 3600 { return "\(Int((seconds / 3600).rounded())) hours" }
        return "\(Int((seconds / 86_400).rounded())) days"
    }
}
