import CoreGraphics

/// Where the desktop bunny stands: on the bottom of a screen, above the Dock.
public enum Perch {
    public struct Screen: Equatable, Sendable {
        public var id: UInt32
        public var frame: CGRect
        public var free: CGRect
        /// `free` is the part the menu bar and the Dock leave.
        public init(id: UInt32, frame: CGRect, free: CGRect) {
            self.id = id
            self.frame = frame
            self.free = free
        }
    }
    /// Half the room it needs at each side, in points.
    public static let half = 84.0
    private static func span(_ s: Screen) -> (from: Double, length: Double) {
        let from = s.free.minX + half
        let to = s.free.maxX - half
        return to > from ? (from, to - from) : (s.free.midX, 0)
    }
    /// `along` is 0 at the left end and 1 at the right. Without its own screen it stands on the first one,
    /// and goes back when that screen returns.
    public static func stand(
        on id: UInt32?, along: Double, screens: [Screen]
    ) -> (screen: Screen, foot: CGPoint)? {
        guard let s = screens.first(where: { $0.id == id }) ?? screens.first else { return nil }
        let (from, length) = span(s)
        let part = min(1, max(0, along.isFinite ? along : 0.8))
        return (s, CGPoint(x: from + length * part, y: s.free.minY))
    }
    public static func along(_ x: Double, on s: Screen) -> Double {
        let (from, length) = span(s)
        return length > 0 ? min(1, max(0, (x - from) / length)) : 0.5
    }
}
