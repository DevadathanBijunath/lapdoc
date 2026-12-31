import CoreGraphics

/// Where a click on the desktop bunny counts.
/// Everything outside these boxes belongs to whatever is underneath.
extension Bunny {
    /// Three boxes stacked inside the body, following how it leans and squashes.
    public var touchable: [CGRect] {
        [(142.0, -4.0, -88.0), (128, -88, -170), (92, -170, -242)].map { half, low, high in
            let p = [place(-half, low), place(half, low), place(-half, high), place(half, high)]
            // the inner edges, so that a leaning body never claims empty space beside it
            let left = max(p[0].x, p[2].x)
            let right = min(p[1].x, p[3].x)
            let top = max(p[2].y, p[3].y)
            let bottom = min(p[0].y, p[1].y)
            return CGRect(x: left, y: top, width: max(0, right - left), height: max(0, bottom - top))
        }.filter { $0.width > 8 && $0.height > 2 }
    }
}
extension Pile {
    /// One box for each app that sits on its head.
    public var touchable: [(id: String, box: CGRect)] {
        items.filter { $0.phase == .stacked }.map { item in
            let side = item.half * 2
            return (
                item.id, CGRect(x: item.at.x - item.half, y: item.at.y - item.half, width: side, height: side)
            )
        }
    }
}

/// How fast something was moving when it was let go.
public struct Toss {
    private var trail: [(at: Point, time: Double)] = []
    public init() {}
    public mutating func add(_ p: Point, at time: Double) {
        trail.append((p, time))
        if trail.count > 6 { trail.removeFirst() }
    }
    /// Units a second. Zero when it was held still before letting go.
    public func speed(at time: Double) -> Point {
        guard let a = trail.first, let z = trail.last, time - z.time < 0.1 else { return .zero }
        return (z.at - a.at) / max(0.016, z.time - a.time)
    }
}
