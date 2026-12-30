import CoreGraphics
import Foundation

public typealias Point = SIMD2<Double>

func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { min(b, max(a, v)) }
func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

/// Smooth random numbers in -1...1 that are the same every time.
func noise(_ x: Double, _ seed: Double) -> Double {
    func hash(_ n: Double) -> Double { let s = sin(n * 127.1 + 11.7) * 43758.5453; return s - s.rounded(.down) }
    let i = x.rounded(.down), f = x - i, u = f * f * (3 - 2 * f)
    return mix(hash(i + seed * 57), hash(i + 1 + seed * 57), u) * 2 - 1
}

/// A smooth curve through the points (Catmull-Rom), `k` steps between each pair.
public func smooth(_ p: [Point], closed: Bool, _ k: Int = 7) -> [Point] {
    let n = p.count
    func at(_ i: Int) -> Point { closed ? p[(i + n) % n] : p[min(max(i, 0), n - 1)] }
    var out: [Point] = []
    out.reserveCapacity(n * k + 1)
    for i in 0..<(closed ? n : n - 1) {
        let a = at(i - 1), b = at(i), c = at(i + 1), d = at(i + 2)
        let c1 = c - a, c2 = 2 * a - 5 * b + 4 * c - d, c3 = 3 * b - a - 3 * c + d
        for j in 0..<k {
            let t = Double(j) / Double(k)
            out.append(0.5 * (2 * b + c1 * t + c2 * (t * t) + c3 * (t * t * t)))
        }
    }
    if !closed { out.append(p[n - 1]) }
    return out
}

public func oval(_ c: Point, _ rx: Double, _ ry: Double, _ r: Double = 0) -> [Point] {
    (0..<10).map { i in
        let a = Double(i) / 10 * 2 * .pi, x = cos(a) * rx, y = sin(a) * ry
        return Point(c.x + x * cos(r) - y * sin(r), c.y + x * sin(r) + y * cos(r))
    }
}

/// Turns a line into the outline of a hand-pressed pencil stroke, ready to fill as one shape.
/// The wobble and pressure depend only on the line's seed and the wobble frame, so they are worked out once and kept.
public final class Pencil {
    public static let width = 3.6, boil = 2.1, passes = 2
    private struct Key: Hashable { var seed: Int, frame: Int }
    private var wobble: [Key: [Point]] = [:], pressure: [Int: [Double]] = [:]
    public init() {}

    private func wobble(_ seed: Int, _ frame: Int, _ n: Int) -> [Point] {
        let key = Key(seed: seed, frame: frame)
        if let w = wobble[key], w.count >= n { return w }
        let w = (0..<n).map { i in
            Point(noise(Double(i) * 0.23, Double(seed + frame * 9)), noise(Double(i) * 0.23, Double(seed + 40 + frame * 9))) * Self.boil
        }
        wobble[key] = w
        return w
    }
    private func pressure(_ seed: Int, _ n: Int) -> [Double] {
        if let p = pressure[seed], p.count >= n { return p }
        let p = (0..<n).map { 0.8 + 0.5 * noise(Double($0) * 0.3, Double(seed)) }
        pressure[seed] = p
        return p
    }

    /// One closed outline per pass.
    public func strokes(_ line: [Point], seed: Int, width: Double = Pencil.width, closed: Bool = false, frame: Int) -> [[Point]] {
        let base = closed ? line + [line[0], line[1]] : line, n = base.count
        return (0..<Self.passes).map { k in
            let off = wobble(seed + k * 13, frame % 4, n), press = pressure(seed + k, n)
            var left: [Point] = [], right: [Point] = []
            left.reserveCapacity(2 * n + 6); right.reserveCapacity(n)
            var first = Point(1, 0), last = Point(1, 0), r0 = 0.0, r1 = 0.0
            for i in 0..<n {
                let here = base[i] + off[i], a = i > 0 ? base[i - 1] + off[i - 1] : here, b = i < n - 1 ? base[i + 1] + off[i + 1] : here
                let along = b - a, len = max((along * along).sum().squareRoot(), 1e-6), dir = along / len, j = max(i, 1)
                let end = closed ? 1 : min(1, Double(min(j, n - j)) / (Double(n) * 0.22) + 0.35)
                let r = max(0.8, width * end * press[j]) / 2, side = Point(-dir.y, dir.x) * r
                left.append(here + side); right.append(here - side)
                if i == 0 { first = dir; r0 = r }
                if i == n - 1 { last = dir; r1 = r }
            }
            // rounded ends
            let tip = base[n - 1] + off[n - 1], start = base[0] + off[0]
            left.append(tip + last * r1)
            left.append(contentsOf: right.reversed())
            left.append(start - first * r0)
            return left
        }
    }
}

/// How fast something was moving when it was let go.
public struct Toss {
    private var trail: [(at: Point, time: Double)] = []
    public init() {}
    public mutating func add(_ p: Point, at time: Double) { trail.append((p, time)); if trail.count > 6 { trail.removeFirst() } }
    /// Units a second. Zero when it was held still before letting go.
    public func speed(at time: Double) -> Point {
        guard let a = trail.first, let z = trail.last, time - z.time < 0.1 else { return .zero }
        return (z.at - a.at) / max(0.016, z.time - a.time)
    }
}

/// Where the desktop bunny stands: on the bottom of a screen, above the Dock.
public enum Perch {
    public struct Screen: Equatable, Sendable {
        public var id: UInt32, frame: CGRect, free: CGRect
        /// `free` is the part the menu bar and the Dock leave.
        public init(id: UInt32, frame: CGRect, free: CGRect) { self.id = id; self.frame = frame; self.free = free }
    }
    /// Half the room it needs at each side, in points.
    public static let half = 84.0
    private static func span(_ s: Screen) -> (from: Double, length: Double) {
        let from = s.free.minX + half, to = s.free.maxX - half
        return to > from ? (from, to - from) : (s.free.midX, 0)
    }
    /// `along` is 0 at the left end and 1 at the right. Without its own screen it stands on the first one, and goes back when that screen returns.
    public static func stand(on id: UInt32?, along: Double, screens: [Screen]) -> (screen: Screen, foot: CGPoint)? {
        guard let s = screens.first(where: { $0.id == id }) ?? screens.first else { return nil }
        let (from, length) = span(s)
        return (s, CGPoint(x: from + length * min(1, max(0, along.isFinite ? along : 0.8)), y: s.free.minY))
    }
    public static func along(_ x: Double, on s: Screen) -> Double {
        let (from, length) = span(s)
        return length > 0 ? min(1, max(0, (x - from) / length)) : 0.5
    }
}
