import Foundation

/// Turns a line into the outline of a hand-pressed pencil stroke, ready to fill as one shape.
/// The wobble and pressure depend only on the line's seed and the wobble frame, so they are kept.
public final class Pencil {
    public static let width = 3.6
    /// How far the wobble moves the line.
    public static let boil = 2.1
    /// Every line is drawn twice, a little differently, like a real sketch.
    public static let passes = 2
    private struct Key: Hashable { var seed: Int, frame: Int }
    private var wobble: [Key: [Point]] = [:]
    private var pressure: [Int: [Double]] = [:]
    public init() {}

    private func wobble(_ seed: Int, _ frame: Int, _ n: Int) -> [Point] {
        let key = Key(seed: seed, frame: frame)
        if let w = wobble[key], w.count >= n { return w }
        let w = (0..<n).map { i in
            Point(
                noise(Double(i) * 0.23, Double(seed + frame * 9)),
                noise(Double(i) * 0.23, Double(seed + 40 + frame * 9))) * Self.boil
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
    public func strokes(
        _ line: [Point], seed: Int, width: Double = Pencil.width, closed: Bool = false, frame: Int
    ) -> [[Point]] {
        let base = closed ? line + [line[0], line[1]] : line
        let n = base.count
        return (0..<Self.passes).map { k in
            let off = wobble(seed + k * 13, frame % 4, n)
            let press = pressure(seed + k, n)
            var left: [Point] = []
            var right: [Point] = []
            left.reserveCapacity(2 * n + 6)
            right.reserveCapacity(n)
            var first = Point(1, 0)
            var last = Point(1, 0)
            var r0 = 0.0
            var r1 = 0.0
            for i in 0..<n {
                let here = base[i] + off[i]
                let a = i > 0 ? base[i - 1] + off[i - 1] : here
                let b = i < n - 1 ? base[i + 1] + off[i + 1] : here
                let along = b - a
                let len = max((along * along).sum().squareRoot(), 1e-6)
                let dir = along / len
                let j = max(i, 1)
                let end = closed ? 1 : min(1, Double(min(j, n - j)) / (Double(n) * 0.22) + 0.35)
                let r = max(0.8, width * end * press[j]) / 2
                let side = Point(-dir.y, dir.x) * r
                left.append(here + side)
                right.append(here - side)
                if i == 0 {
                    first = dir
                    r0 = r
                }
                if i == n - 1 {
                    last = dir
                    r1 = r
                }
            }
            // rounded ends
            let tip = base[n - 1] + off[n - 1]
            let start = base[0] + off[0]
            left.append(tip + last * r1)
            left.append(contentsOf: right.reversed())
            left.append(start - first * r0)
            return left
        }
    }
}
