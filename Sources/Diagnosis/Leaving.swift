import Foundation

/// An app that was asked to quit. Nothing here can close it: it only decides what may be said and shown.
/// The bunny kicks when, and only when, this says `closed`.
public struct Leaving: Equatable, Sendable {
    public enum News: Equatable, Sendable { case closed, stillOpen }
    /// Seconds to wait before saying it is still open, and how long to go on watching after that.
    public static let patience = 8.0
    public static let watch = 180.0

    public let id: String
    public let name: String
    private let since: Double
    private var saidStillOpen = false
    public private(set) var isOver = false

    public init(id: String, name: String, at time: Double) {
        self.id = id
        self.name = name
        since = time
    }

    /// `wasAsked` is false when macOS would not even pass the request on. Gives each piece of news once.
    public mutating func see(isOpen: Bool, wasAsked: Bool = true, at time: Double) -> News? {
        guard !isOver else { return nil }
        if !isOpen {
            isOver = true
            return .closed
        }
        let waited = time - since
        if waited >= Self.watch || !wasAsked { isOver = true }
        guard !saidStillOpen, isOver || waited >= Self.patience else { return nil }
        saidStillOpen = true
        return .stillOpen
    }
}
