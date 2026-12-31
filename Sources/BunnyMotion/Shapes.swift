import Foundation

/// Small maths that the bunny, the pile and the pencil share.

public typealias Point = SIMD2<Double>

func clamp(_ v: Double, _ low: Double, _ high: Double) -> Double { min(high, max(low, v)) }
/// `a` at 0, `b` at 1.
func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

/// Smooth random numbers in -1...1 that are the same every time.
func noise(_ x: Double, _ seed: Double) -> Double {
    func hash(_ n: Double) -> Double {
        let s = sin(n * 127.1 + 11.7) * 43758.5453
        return s - s.rounded(.down)
    }
    let i = x.rounded(.down)
    let f = x - i
    let u = f * f * (3 - 2 * f)
    return mix(hash(i + seed * 57), hash(i + 1 + seed * 57), u) * 2 - 1
}

/// A smooth curve through the points (Catmull-Rom), `k` steps between each pair.
public func smooth(_ p: [Point], closed: Bool, _ k: Int = 7) -> [Point] {
    let n = p.count
    func at(_ i: Int) -> Point { closed ? p[(i + n) % n] : p[min(max(i, 0), n - 1)] }
    var out: [Point] = []
    out.reserveCapacity(n * k + 1)
    for i in 0..<(closed ? n : n - 1) {
        let a = at(i - 1)
        let b = at(i)
        let c = at(i + 1)
        let d = at(i + 2)
        let c1 = c - a
        let c2 = 2 * a - 5 * b + 4 * c - d
        let c3 = 3 * b - a - 3 * c + d
        for j in 0..<k {
            let t = Double(j) / Double(k)
            out.append(0.5 * (2 * b + c1 * t + c2 * (t * t) + c3 * (t * t * t)))
        }
    }
    if !closed { out.append(p[n - 1]) }
    return out
}

/// Ten points round an oval, turned by `r`.
public func oval(_ c: Point, _ rx: Double, _ ry: Double, _ r: Double = 0) -> [Point] {
    (0..<10).map { i in
        let a = Double(i) / 10 * 2 * .pi
        let x = cos(a) * rx
        let y = sin(a) * ry
        return Point(c.x + x * cos(r) - y * sin(r), c.y + x * sin(r) + y * cos(r))
    }
}
