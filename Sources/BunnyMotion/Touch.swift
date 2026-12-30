import CoreGraphics

/// Where a click on the desktop bunny counts. Everything outside these boxes belongs to whatever is underneath.
extension Bunny {
    /// Three boxes stacked inside the body, following how it leans and squashes.
    public var touchable: [CGRect] {
        [(142.0, -4.0, -88.0), (128, -88, -170), (92, -170, -242)].map { half, low, high in
            let p = [place(-half, low), place(half, low), place(-half, high), place(half, high)]
            // the inner edges, so that a leaning body never claims empty space beside it
            let left = max(p[0].x, p[2].x), right = min(p[1].x, p[3].x), top = max(p[2].y, p[3].y), bottom = min(p[0].y, p[1].y)
            return CGRect(x: left, y: top, width: max(0, right - left), height: max(0, bottom - top))
        }.filter { $0.width > 8 && $0.height > 2 }
    }
}
extension Pile {
    /// One box for each app that sits on its head.
    public var touchable: [(id: String, box: CGRect)] {
        items.filter { $0.phase == .stacked }.map { ($0.id, CGRect(x: $0.at.x - $0.half, y: $0.at.y - $0.half, width: $0.half * 2, height: $0.half * 2)) }
    }
}
