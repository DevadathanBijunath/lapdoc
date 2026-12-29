import BunnyMotion
import SwiftUI

/// Draws the bunny in blue pencil with the colour slightly outside the lines, like a cheap print.
/// (0, 0) is the floor under its middle; it stands about 250 units tall without its ears.
struct BunnyDrawing {
    static let line = Color(red: 0.169, green: 0.235, blue: 0.471)     // #2B3C78
    static let fur = Color.white
    static let caramel = Color(red: 0.949, green: 0.639, blue: 0.235)  // #F2A33C
    static let pink = Color(red: 0.961, green: 0.557, blue: 0.518)
    static let cloth = Color(red: 0.941, green: 0.380, blue: 0.310)
    static let ice = Color(red: 0.525, green: 0.773, blue: 0.867)
    static let floor = Color(red: 0.169, green: 0.235, blue: 0.471).opacity(0.13)
    private static let w = Pencil.width, thin = Pencil.width * 0.82, shift = 7.0
    private static let body: [Point] = [[3, -250], [56, -239], [101, -203], [131, -146], [150, -78], [139, -20], [66, 0], [-60, 0], [-141, -18], [-153, -76], [-133, -143], [-104, -201], [-55, -240]]
    private static let patch: [Point] = [[36, -250], [32, -190], [27, -140], [40, -100], [76, -84], [112, -100], [128, -140], [150, -180], [110, -250]]
    private static let earWidth = [21.0, 27, 31, 31, 27, 19]

    let b: Bunny
    let pencil: Pencil
    let c: GraphicsContext
    /// Something else is on its head, so no ice bag.
    var loaded = false
    /// A shadow on the floor. Off on the desktop, where it would catch clicks meant for what is underneath.
    var shaded = true

    // MARK: - Tools

    private func path(_ p: [Point], _ shift: Double = 0) -> Path {
        var out = Path()
        out.addLines(p.map { CGPoint(x: $0.x + shift, y: $0.y + shift * 0.6) })
        out.closeSubpath()
        return out
    }
    private func fill(_ p: [Point], _ color: Color, _ shift: Double = shift) { c.fill(path(p, shift), with: .color(color)) }
    /// A pencil line, a couple of passes, filled as one shape.
    private func ink(_ p: [Point], _ seed: Int, _ width: Double = w, closed: Bool = false) {
        var out = Path()
        for s in pencil.strokes(p, seed: seed, width: width, closed: closed, frame: b.wobbleFrame) {
            out.addLines(s.map { CGPoint(x: $0.x, y: $0.y) }); out.closeSubpath()
        }
        c.fill(out, with: .color(Self.line))
    }
    private func shape(_ p: [Point], _ color: Color, _ seed: Int, _ width: Double = w) {
        let q = smooth(p, closed: true, 5)
        fill(q, color); ink(q, seed, width, closed: true)
    }
    private func disc(_ p: Point, _ rx: Double, _ ry: Double, _ color: Color, turn: Double = 0, in c: GraphicsContext? = nil) {
        var e = Path(ellipseIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
        e = e.applying(CGAffineTransform(translationX: p.x, y: p.y).rotated(by: turn))
        (c ?? self.c).fill(e, with: .color(color))
    }
    private func stroke(_ p: [Point], _ width: Double, _ color: Color, in c: GraphicsContext? = nil) {
        var out = Path(); out.addLines(p.map { CGPoint(x: $0.x, y: $0.y) })
        (c ?? self.c).stroke(out, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    // MARK: - The bunny

    func draw() {
        let melt = b[.melt]
        let near = min(1, max(0.35, 1 + b.py / 260))
        if shaded { disc(Point(b[.px] + 4, 7), 172 * near * (1 + melt * 0.28), 13 * near, Self.floor) }

        let tail = b.place(148, -46)
        shape(oval(Point(tail.x + 6, tail.y), 25, 22), Self.fur, 5)

        let body = smooth(Self.body.map { b.place($0.x, $0.y) }, closed: true)
        fill(body, Self.fur, 0)
        var inside = c
        inside.clip(to: path(body))
        inside.fill(path(smooth(Self.patch.map { b.face($0.x, $0.y, 0.55) }, closed: true, 5), Self.shift), with: .color(Self.caramel))
        ink(body, 1, closed: true)

        b.ears.forEach(ear)
        for d in [-1.0, 1] {
            let k = d == b.side ? b[.foot] : 0, f = b.place(d * 82 * (1 + melt * 0.12), -7), y = b.air ? f.y + 12 : min(f.y, -7)
            shape(oval(Point(f.x + (b.air ? d * 10 : 0) + d * max(0, k - 1) * 24, y - k * 26), 38, 16, d * (b.air ? 0.5 : 0.04) - k * 0.5 * d), Self.fur, 30 + Int(d), Self.w * 0.9)
        }
        face()
        if b.mood == .sick { blanket() } else { paws() }
        if b.mood == .verySick, !loaded { iceBag() }
        b.bits.forEach(bit)
    }

    private func ear(_ e: Bunny.Ear) {
        let ch = b.earChain(e), n = ch.count - 1, right = e.side > 0
        var l: [Point] = [], r: [Point] = [], il: [Point] = [], ir: [Point] = []
        for i in 0..<n {
            let v = ch[min(n, i + 1)] - ch[max(0, i - 1)], len = max((v * v).sum().squareRoot(), 1e-6)
            let side = Point(-v.y, v.x) / len, w = Self.earWidth[i] * (right ? 1.03 : 0.97)
            l.append(ch[i] + side * w); r.append(ch[i] - side * w)
            if i > 0 { let q = w * (i == 1 ? 0.3 : 0.5), o = e.side * -4; il.append(ch[i] + side * (q + o)); ir.append(ch[i] - side * (q - o)) }
        }
        let out = smooth(l + [ch[n]] + r.reversed(), closed: false, 6)
        fill(out + [b.place(e.side * 55, -188)], right ? Self.caramel : Self.fur, right ? Self.shift * 0.6 : 0)
        fill(smooth(il + [ch[n - 1] + (ch[n] - ch[n - 1]) * 0.35] + ir.reversed(), closed: true, 4), Self.pink, Self.shift * 0.6)
        ink(out, 20 + Int(e.side))
    }

    private func face() {
        let lid = min(1, max(0, max(b[.lid], b.blink))), ew = 12.5, eh = 16.5
        for d in [-1.0, 1] {
            let p = b.face(d * 63, -113), id = Int(d)
            if b[.squint] > 0.5 {
                let k = 15 * d
                ink(smooth([[p.x + k, p.y - 11], [p.x - k * 0.6, p.y], [p.x + k, p.y + 9]], closed: false, 5), 70 + id, Self.thin)
            } else if lid > 0.85 {
                ink(smooth([[p.x - 15, p.y + 1], [p.x, p.y + 9], [p.x + 15, p.y + 1]], closed: false, 5), 72 + id, Self.thin)
            } else {
                let y = p.y - eh + lid * eh * 1.7
                var open = c
                if lid > 0 { open.clip(to: Path(CGRect(x: p.x - 40, y: y, width: 80, height: 60))) }
                disc(p, ew, eh, Self.line, turn: d * 0.06, in: open)
                disc(Point(p.x - 4, p.y - 6 + lid * 8), 3.6, 4.4, Self.fur, turn: -0.4, in: open)
                if lid > 0.2 {
                    let sad: Double = switch b.mood { case .sick: 7; case .verySick: 5; case .tired: 2.5; default: 0 }
                    ink(smooth([[p.x - 17, y - sad * d], [p.x + 17, y + sad * d]], closed: false, 8), 74 + id, Self.thin)
                }
            }
            let q = b.face(d * 100, -86, 0.8)       // cheeks: two quick strokes
            for k in [-7.0, 7] { stroke([[q.x + k + 4, q.y - 6], [q.x + k - 3, q.y + 7]], 6, Self.pink) }
        }

        let sniff = b.calm || b.mood == .verySick ? 0 : max(0, sin(b.t * 1.1)) * sin(b.t * 21) * 2.1 + b.twitch
        let n = b.face(0, -99 - sniff * 0.5, 1.35), o = min(1.2, max(0, b[.open])), my = n.y + 14
        func mouth(_ p: [Point], _ seed: Int) { ink(smooth(p, closed: false, 6), seed, Self.thin * 0.9) }
        if o > 0.12 {
            let w = 13 + o * 5, g = o * 30
            let q = smooth([[n.x - w, my], [n.x, my - 3], [n.x + w, my], [n.x + w * 0.72, my + g * 0.75], [n.x, my + g], [n.x - w * 0.72, my + g * 0.75]], closed: true, 5)
            fill(q, Self.line, 0)
            var inside = c
            inside.clip(to: path(q))
            disc(Point(n.x, my + g * 0.95), w * 0.7, g * 0.42, Self.pink, in: inside)
            if b.mouth != .yawn, o > 0.4 { inside.fill(Path(CGRect(x: n.x - 5.5, y: my - 5, width: 11, height: 12)), with: .color(.white)) }
        } else {
            switch b.mouth {
            case .cat:
                mouth([[n.x, n.y + 5], [n.x - 3, my + 1], [n.x - 12, my + 3], [n.x - 18, my - 3]], 80)
                mouth([[n.x, n.y + 5], [n.x + 3, my + 1], [n.x + 12, my + 3], [n.x + 18, my - 4]], 81)
            case .wobble: mouth([[n.x - 17, my + 5], [n.x - 9, my], [n.x - 1, my + 5], [n.x + 8, my], [n.x + 16, my + 4]], 82)
            case .small: mouth([[n.x - 6, my], [n.x, my + 3], [n.x + 6, my]], 83)
            case .flat, .yawn: mouth([[n.x - 11, my + 3], [n.x, my + 1], [n.x + 11, my + 4]], 84)
            }
        }
        let nose = smooth([[n.x - 9, n.y - 5 - sniff], [n.x, n.y - 7], [n.x + 9, n.y - 5 - sniff], [n.x + 1, n.y + 5]], closed: true, 4)
        fill(nose, Self.pink, 0); ink(nose, 85, Self.thin * 0.6, closed: true)
        if b.bubble > 0.05 {
            let r = 27 * b.bubble, at = Point(n.x + 14 + r * 0.8, n.y + r * 0.3)
            disc(at, r, r * 0.94, Self.ice.opacity(0.75))
            ink(smooth(oval(at, r, r * 0.94), closed: true, 4), 86, Self.thin * 0.6, closed: true)
        }
    }

    private func paws() {
        for d in [-1.0, 1] {
            let p = d < 0 ? b.place(b[.pawLx], b[.pawLy]) : b.place(b[.pawRx], b[.pawRy])
            if b.action == .wave, d > 0, p.y < -70 {        // a short arm that grows out of the body
                let sh = b.place(106, -58), arm = smooth([sh, [sh.x + (p.x - sh.x) * 0.6 + 6, sh.y + (p.y - sh.y) * 0.45], p], closed: false, 9)
                stroke(arm, 30 + Self.w * 1.9, Self.line); stroke(arm, 30, Self.fur)
                disc(Point(sh.x - 6, sh.y + 4), 23, 23, Self.fur)
            }
            shape(oval(p, 19, 15, d * 0.15), Self.fur, 40 + Int(d), Self.w * 0.85)
        }
    }

    /// Wrapped round like a burrito.
    private func blanket() {
        func P(_ x: Double, _ y: Double) -> Point { let q = b.place(x, y); return Point(q.x, q.y + (y < -30 ? (1 - b[.prop]) * 90 : 0)) }
        shape([P(-146, -112), P(-96, -84), P(-30, -64), P(34, -62), P(98, -80), P(144, -112), P(172, -62), P(168, -8), P(60, 6), P(-60, 6), P(-168, -8), P(-172, -60)], Self.cloth, 50)
        ink(smooth([P(-140, -96), P(-60, -58), P(28, -30), P(74, 3)], closed: false), 52, Self.w * 0.8)
        for (x, y) in [(-112.0, -44.0), (-58, -20), (70, -36), (118, -54), (122, -18), (-10, -10)] { disc(P(x, y), 5, 5, Self.fur) }
    }

    private func iceBag() {
        let q = b.place(-6, -252), w = sin(b.t * 1.5) * 1.5 + b.leanSpeed * 5, y = q.y - (1 - b[.prop]) * 160
        shape([[q.x - 52, y + 6], [q.x - 40, y - 20], [q.x - 14 + w, y - 34], [q.x + 16 + w, y - 33], [q.x + 44, y - 18], [q.x + 54, y + 8], [q.x + 10, y + 17]], Self.ice, 60)
        shape(oval(Point(q.x + w * 1.6, y - 40), 15, 9), Self.fur, 61, Self.w * 0.8)
    }

    private func bit(_ p: Bunny.Bit) {
        let left = 1 - p.t / p.life, alpha = min(1, left * 1.6)
        switch p.kind {
        case .dust: disc(Point(p.at.x + b[.px], p.at.y), p.r * (0.6 + p.t * 2.2), p.r * (0.6 + p.t * 2.2), Self.fur.opacity(alpha))
        case .line: stroke([p.at, p.at + p.v / max((p.v * p.v).sum().squareRoot(), 1e-6) * 24 * left], Self.thin, Self.line.opacity(alpha))
        }
    }
}
