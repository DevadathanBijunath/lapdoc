import BunnyMotion
import SwiftUI

/// Draws the bunny in blue pencil with the colour slightly outside the lines, like a cheap print.
/// (0, 0) is the floor under its middle; it stands about 250 units tall without its ears.
struct BunnyDrawing {
    static let line = Color(red: 0.169, green: 0.235, blue: 0.471)  // #2B3C78
    static let fur = Color.white
    static let caramel = Color(red: 0.949, green: 0.639, blue: 0.235)  // #F2A33C
    static let pink = Color(red: 0.961, green: 0.557, blue: 0.518)
    static let cloth = Color(red: 0.941, green: 0.380, blue: 0.310)
    static let ice = Color(red: 0.525, green: 0.773, blue: 0.867)
    static let floor = Color(red: 0.169, green: 0.235, blue: 0.471).opacity(0.13)
    private static let w = Pencil.width
    private static let thin = Pencil.width * 0.82
    /// How far the colour lies outside the lines.
    private static let shift = 7.0
    /// The outline of the body, and the caramel patch over one eye.
    private static let body: [Point] = [
        [3, -250], [56, -239], [101, -203], [131, -146], [150, -78], [139, -20], [66, 0], [-60, 0],
        [-141, -18], [-153, -76], [-133, -143], [-104, -201], [-55, -240],
    ]
    private static let patch: [Point] = [
        [36, -250], [32, -190], [27, -140], [40, -100], [76, -84], [112, -100], [128, -140], [150, -180],
        [110, -250],
    ]
    /// Half the width of an ear at each joint, root to tip.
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
    private func fill(_ p: [Point], _ color: Color, _ shift: Double = shift) {
        c.fill(path(p, shift), with: .color(color))
    }
    /// A pencil line, a couple of passes, filled as one shape.
    private func ink(_ p: [Point], _ seed: Int, _ width: Double = w, closed: Bool = false) {
        var out = Path()
        for s in pencil.strokes(p, seed: seed, width: width, closed: closed, frame: b.wobbleFrame) {
            out.addLines(s.map { CGPoint(x: $0.x, y: $0.y) })
            out.closeSubpath()
        }
        c.fill(out, with: .color(Self.line))
    }
    /// Coloured in, with a line round it.
    private func shape(_ p: [Point], _ color: Color, _ seed: Int, _ width: Double = w) {
        let q = smooth(p, closed: true, 5)
        fill(q, color)
        ink(q, seed, width, closed: true)
    }
    private func disc(
        _ p: Point, _ rx: Double, _ ry: Double, _ color: Color, turn: Double = 0, in c: GraphicsContext? = nil
    ) {
        var e = Path(ellipseIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
        e = e.applying(CGAffineTransform(translationX: p.x, y: p.y).rotated(by: turn))
        (c ?? self.c).fill(e, with: .color(color))
    }
    private func stroke(_ p: [Point], _ width: Double, _ color: Color, in c: GraphicsContext? = nil) {
        var out = Path()
        out.addLines(p.map { CGPoint(x: $0.x, y: $0.y) })
        (c ?? self.c).stroke(
            out, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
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
        inside.fill(
            path(smooth(Self.patch.map { b.face($0.x, $0.y, 0.55) }, closed: true, 5), Self.shift),
            with: .color(Self.caramel))
        ink(body, 1, closed: true)

        b.ears.forEach(ear)
        foot(-1)
        foot(1)
        face()
        if b.mood == .sick { blanket() } else { paws() }
        if b.mood == .verySick, !loaded { iceBag() }
        b.bits.forEach(bit)
    }

    /// `side` is -1 for left and 1 for right, here and below.
    private func foot(_ side: Double) {
        let lift = side == b.side ? b[.foot] : 0
        let at = b.place(side * 82 * (1 + b[.melt] * 0.12), -7)
        let x = at.x + (b.air ? side * 10 : 0) + side * max(0, lift - 1) * 24
        let y = (b.air ? at.y + 12 : min(at.y, -7)) - lift * 26
        let turn = side * (b.air ? 0.5 : 0.04) - lift * 0.5 * side
        shape(oval(Point(x, y), 38, 16, turn), Self.fur, 30 + Int(side), Self.w * 0.9)
    }

    private func ear(_ e: Bunny.Ear) {
        let chain = b.earChain(e)
        let last = chain.count - 1
        let tip = chain[last]
        let isRight = e.side > 0
        // Both edges of the ear, and of the pink inside it.
        var left: [Point] = []
        var right: [Point] = []
        var innerLeft: [Point] = []
        var innerRight: [Point] = []
        for i in 0..<last {
            let along = chain[min(last, i + 1)] - chain[max(0, i - 1)]
            let length = max((along * along).sum().squareRoot(), 1e-6)
            let across = Point(-along.y, along.x) / length
            let width = Self.earWidth[i] * (isRight ? 1.03 : 0.97)
            left.append(chain[i] + across * width)
            right.append(chain[i] - across * width)
            if i > 0 {
                let inner = width * (i == 1 ? 0.3 : 0.5)
                let off = e.side * -4
                innerLeft.append(chain[i] + across * (inner + off))
                innerRight.append(chain[i] - across * (inner - off))
            }
        }
        let outline = smooth(left + [tip] + right.reversed(), closed: false, 6)
        let root = b.place(e.side * 55, -188)
        fill(outline + [root], isRight ? Self.caramel : Self.fur, isRight ? Self.shift * 0.6 : 0)
        let innerTip = chain[last - 1] + (tip - chain[last - 1]) * 0.35
        let inside = smooth(innerLeft + [innerTip] + innerRight.reversed(), closed: true, 4)
        fill(inside, Self.pink, Self.shift * 0.6)
        ink(outline, 20 + Int(e.side))
    }

    // MARK: - The face

    private func face() {
        for side in [-1.0, 1] {
            eye(side)
            let cheek = b.face(side * 100, -86, 0.8)  // two quick strokes
            for k in [-7.0, 7] {
                stroke([[cheek.x + k + 4, cheek.y - 6], [cheek.x + k - 3, cheek.y + 7]], 6, Self.pink)
            }
        }
        let sniff =
            b.calm || b.mood == .verySick ? 0 : max(0, sin(b.t * 1.1)) * sin(b.t * 21) * 2.1 + b.twitch
        let n = b.face(0, -99 - sniff * 0.5, 1.35)
        mouth(under: n)
        let nose = smooth(
            [[n.x - 9, n.y - 5 - sniff], [n.x, n.y - 7], [n.x + 9, n.y - 5 - sniff], [n.x + 1, n.y + 5]],
            closed: true, 4)
        fill(nose, Self.pink, 0)
        ink(nose, 85, Self.thin * 0.6, closed: true)
        if b.bubble > 0.05 {  // asleep
            let r = 27 * b.bubble
            let at = Point(n.x + 14 + r * 0.8, n.y + r * 0.3)
            disc(at, r, r * 0.94, Self.ice.opacity(0.75))
            ink(smooth(oval(at, r, r * 0.94), closed: true, 4), 86, Self.thin * 0.6, closed: true)
        }
    }

    /// Pressed shut, closed, or open with the lid some way down.
    private func eye(_ side: Double) {
        let p = b.face(side * 63, -113)
        let id = Int(side)
        let lid = min(1, max(0, max(b[.lid], b.blink)))
        if b[.squint] > 0.5 {
            let k = 15 * side
            let line = smooth(
                [[p.x + k, p.y - 11], [p.x - k * 0.6, p.y], [p.x + k, p.y + 9]], closed: false, 5)
            return ink(line, 70 + id, Self.thin)
        }
        if lid > 0.85 {
            let line = smooth(
                [[p.x - 15, p.y + 1], [p.x, p.y + 9], [p.x + 15, p.y + 1]], closed: false, 5)
            return ink(line, 72 + id, Self.thin)
        }
        let height = 16.5
        let y = p.y - height + lid * height * 1.7
        var open = c
        if lid > 0 { open.clip(to: Path(CGRect(x: p.x - 40, y: y, width: 80, height: 60))) }
        disc(p, 12.5, height, Self.line, turn: side * 0.06, in: open)
        disc(Point(p.x - 4, p.y - 6 + lid * 8), 3.6, 4.4, Self.fur, turn: -0.4, in: open)
        guard lid > 0.2 else { return }
        /// How much the lid slopes down on the outside.
        let sad: Double =
            switch b.mood {
            case .sick: 7
            case .verySick: 5
            case .tired: 2.5
            default: 0
            }
        let edge = smooth([[p.x - 17, y - sad * side], [p.x + 17, y + sad * side]], closed: false, 8)
        ink(edge, 74 + id, Self.thin)
    }

    private func mouth(under n: Point) {
        let y = n.y + 14
        let open = min(1.2, max(0, b[.open]))
        if open > 0.12 { return openMouth(x: n.x, y: y, open) }
        func line(_ p: [Point], _ seed: Int) { ink(smooth(p, closed: false, 6), seed, Self.thin * 0.9) }
        switch b.mouth {
        case .cat:
            line([[n.x, n.y + 5], [n.x - 3, y + 1], [n.x - 12, y + 3], [n.x - 18, y - 3]], 80)
            line([[n.x, n.y + 5], [n.x + 3, y + 1], [n.x + 12, y + 3], [n.x + 18, y - 4]], 81)
        case .wobble:
            let wave: [Point] = [
                [n.x - 17, y + 5], [n.x - 9, y], [n.x - 1, y + 5], [n.x + 8, y], [n.x + 16, y + 4],
            ]
            line(wave, 82)
        case .small: line([[n.x - 6, y], [n.x, y + 3], [n.x + 6, y]], 83)
        case .flat, .yawn: line([[n.x - 11, y + 3], [n.x, y + 1], [n.x + 11, y + 4]], 84)
        }
    }

    private func openMouth(x: Double, y: Double, _ open: Double) {
        let width = 13 + open * 5
        let deep = open * 30
        let lips = smooth(
            [
                [x - width, y], [x, y - 3], [x + width, y], [x + width * 0.72, y + deep * 0.75],
                [x, y + deep], [x - width * 0.72, y + deep * 0.75],
            ], closed: true, 5)
        fill(lips, Self.line, 0)
        var inside = c
        inside.clip(to: path(lips))
        disc(Point(x, y + deep * 0.95), width * 0.7, deep * 0.42, Self.pink, in: inside)
        if b.mouth != .yawn, open > 0.4 {  // the front teeth
            inside.fill(Path(CGRect(x: x - 5.5, y: y - 5, width: 11, height: 12)), with: .color(.white))
        }
    }

    // MARK: - Paws, blanket and ice bag

    private func paws() {
        for side in [-1.0, 1] {
            let p = side < 0 ? b.place(b[.pawLx], b[.pawLy]) : b.place(b[.pawRx], b[.pawRy])
            if b.action == .wave, side > 0, p.y < -70 { arm(to: p) }
            shape(oval(p, 19, 15, side * 0.15), Self.fur, 40 + Int(side), Self.w * 0.85)
        }
    }
    /// A short arm that grows out of the body.
    private func arm(to paw: Point) {
        let shoulder = b.place(106, -58)
        let elbow = Point(
            shoulder.x + (paw.x - shoulder.x) * 0.6 + 6, shoulder.y + (paw.y - shoulder.y) * 0.45)
        let line = smooth([shoulder, elbow, paw], closed: false, 9)
        stroke(line, 30 + Self.w * 1.9, Self.line)
        stroke(line, 30, Self.fur)
        disc(Point(shoulder.x - 6, shoulder.y + 4), 23, 23, Self.fur)
    }

    /// Wrapped round like a burrito.
    private func blanket() {
        func P(_ x: Double, _ y: Double) -> Point {
            let q = b.place(x, y)
            return Point(q.x, q.y + (y < -30 ? (1 - b[.prop]) * 90 : 0))
        }
        shape(
            [
                P(-146, -112), P(-96, -84), P(-30, -64), P(34, -62), P(98, -80), P(144, -112), P(172, -62),
                P(168, -8), P(60, 6), P(-60, 6), P(-168, -8), P(-172, -60),
            ], Self.cloth, 50)
        ink(smooth([P(-140, -96), P(-60, -58), P(28, -30), P(74, 3)], closed: false), 52, Self.w * 0.8)
        for (x, y) in [(-112.0, -44.0), (-58, -20), (70, -36), (118, -54), (122, -18), (-10, -10)] {
            disc(P(x, y), 5, 5, Self.fur)
        }
    }

    private func iceBag() {
        let q = b.place(-6, -252)
        let w = sin(b.t * 1.5) * 1.5 + b.leanSpeed * 5
        let y = q.y - (1 - b[.prop]) * 160
        shape(
            [
                [q.x - 52, y + 6], [q.x - 40, y - 20], [q.x - 14 + w, y - 34], [q.x + 16 + w, y - 33],
                [q.x + 44, y - 18], [q.x + 54, y + 8], [q.x + 10, y + 17],
            ], Self.ice, 60)
        shape(oval(Point(q.x + w * 1.6, y - 40), 15, 9), Self.fur, 61, Self.w * 0.8)
    }

    /// Dust that grows and fades, or a line that gets shorter as it flies.
    private func bit(_ p: Bunny.Bit) {
        let left = 1 - p.t / p.life
        let alpha = min(1, left * 1.6)
        switch p.kind {
        case .dust:
            let r = p.r * (0.6 + p.t * 2.2)
            disc(Point(p.at.x + b[.px], p.at.y), r, r, Self.fur.opacity(alpha))
        case .line:
            let direction = p.v / max((p.v * p.v).sum().squareRoot(), 1e-6)
            stroke([p.at, p.at + direction * 24 * left], Self.thin, Self.line.opacity(alpha))
        }
    }
}
