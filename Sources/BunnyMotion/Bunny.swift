import Foundation

/// The bunny's body: springs for the parts, a physical chain for each ear. Only maths, no drawing.
/// A port of `bunny.js`; the numbers are the same and `golden.json` checks that they stay so.
public final class Bunny {
    public enum Mood: String, CaseIterable, Sendable { case healthy, tired, sick, verySick, sleeping }
    public enum Mouth: Sendable { case cat, flat, wobble, small, yawn }

    /// Everything that moves on a spring.
    public enum Part: Int, CaseIterable, Sendable {
        case sy, lean, rot, px, melt, lid, lookX, lookY, open, pawLx, pawLy, pawRx, pawRy, foot, earL, earR, bendL, bendR, squint, prop
    }
    struct Rest { var sy: Double, ear: (Double, Double), bend: (Double, Double), lid: Double, melt: Double, mouth: Mouth, breath: (Double, Double) }

    /// Rest pose for each mood. Ear angle: 0 is straight up, positive falls outwards.
    static func rest(_ m: Mood) -> Rest {
        switch m {
        case .healthy:  Rest(sy: 1, ear: (0.16, 0.10), bend: (0.02, 0.13), lid: 0, melt: 0, mouth: .cat, breath: (0.012, 3.2))
        case .tired:    Rest(sy: 0.96, ear: (0.7, 1.0), bend: (0.2, 0.3), lid: 0.52, melt: 0.12, mouth: .flat, breath: (0.018, 2.0))
        case .sick:     Rest(sy: 0.94, ear: (1.55, 1.75), bend: (0.3, 0.27), lid: 0.22, melt: 0.2, mouth: .wobble, breath: (0.016, 2.6))
        case .verySick: Rest(sy: 0.86, ear: (1.75, 1.85), bend: (0.17, 0.14), lid: 0.72, melt: 0.95, mouth: .flat, breath: (0.03, 1.5))
        case .sleeping: Rest(sy: 0.88, ear: (1.65, 1.8), bend: (0.27, 0.24), lid: 1, melt: 0.4, mouth: .small, breath: (0.035, 1.35))
        }
    }
    /// Stiffness and damping, in the order of `Part`.
    static let springs: [(Double, Double)] = [
        (260, 13), (120, 10), (190, 16), (90, 15), (40, 11), (420, 34), (70, 14), (70, 14), (300, 22),
        (220, 18), (220, 18), (220, 18), (220, 18), (260, 16), (60, 11), (60, 11), (60, 11), (60, 11), (260, 24), (120, 12),
    ]
    static let joints = 6, segment = 27.0

    public struct Ear {
        public let side: Double
        public var a: [Double]
        var w = [Double](repeating: 0, count: joints)
        var root: Point?
        var speed = Point.zero
    }
    public struct Bit {
        public enum Kind: Sendable { case dust, line }
        public var kind: Kind, at: Point, v: Point, r = 0.0, t = 0.0, life: Double
    }
    struct Doing { var move: Move, t = 0.0 }

    /// No movements of its own and no wobbling lines, for people who turn on Reduce Motion.
    public var calm: Bool
    /// Comes to rest: no blinks or movements of its own until something happens.
    public var isQuiet = false
    /// When set, this is the only thing it does by itself.
    public var onlyIdle: Move?
    /// Where it looks, -1...1 each way.
    public var gaze: Point?
    public internal(set) var mood: Mood, mouth = Mouth.cat, t = 0.0, py = 0.0, air = false, blink = 0.0, bubble = 0.0, twitch = 0.0
    public internal(set) var ears: [Ear], bits: [Bit] = []
    /// What is on its head, 0...1. It sinks under it and its ears get pushed out.
    public var weight = 0.0
    private var sink = 0.0, sinkV = 0.0
    var blinkAt = 1.5, nextIdle = 2.0
    var value = [Double](repeating: 0, count: Part.allCases.count), vel = [Double](repeating: 0, count: Part.allCases.count), to = [Double](repeating: 0, count: Part.allCases.count)
    var vy = 0.0, hopDir = 1.0, doing: Doing?, held: Point?
    let rand: () -> Double

    public init(mood: Mood = .healthy, calm: Bool = false, rand: @escaping () -> Double = { Double.random(in: 0..<1) }) {
        self.mood = mood; self.calm = calm; self.rand = rand
        ears = [-1, 1].map { Ear(side: $0, a: [Double](repeating: $0 * 0.2, count: Self.joints)) }
        rest()
        for p in Part.allCases { value[p.rawValue] = to[p.rawValue] }
        to[Part.prop.rawValue] = 1
        snap()
        nextIdle = 1.6
    }

    public subscript(_ p: Part) -> Double { value[p.rawValue] }
    public var leanSpeed: Double { vel[Part.lean.rawValue] }
    public var action: Move? { doing?.move }
    public var isHeld: Bool { held != nil }
    /// Crouched with its breath held, until `kick` or `relax`.
    public private(set) var isBraced = false
    /// Which way it kicks: 1 is right, -1 is left.
    public private(set) var side = 1.0
    /// The hand-drawn wobble changes 7 times a second.
    public var wobbleFrame: Int { calm ? 0 : Int(t * 7) }
    /// How many pictures a second the current movement needs to look smooth.
    public var picturesPerSecond: Double {
        if held != nil || air || [.binky, .hop, .boop, .kick].contains(action) || fastest > 160 { return 60 }
        return doing != nil || blink > 0 || !bits.isEmpty || fastest > 6 ? 30 : 10       // 10 is plenty for breathing
    }
    /// Speed of the fastest part, in drawing units a second.
    private var fastest: Double {
        max(zip(vel, Self.scale).reduce(0) { max($0, abs($1.0) * $1.1) }, ears.reduce(0) { max($0, $1.w.reduce(0) { max($0, abs($1)) } * 25) })
    }
    /// Roughly how many drawing units one unit of each part moves things.
    static let scale: [Double] = [250, 120, 150, 1, 100, 30, 15, 9, 30, 1, 1, 1, 1, 26, 60, 60, 60, 60, 15, 90]

    func aim(_ p: Part, _ v: Double) { to[p.rawValue] = v }
    func nudge(_ p: Part, _ v: Double) { to[p.rawValue] += v }
    func kick(_ p: Part, _ v: Double) { vel[p.rawValue] += v }
    func paws(_ lx: Double = -31, _ ly: Double = -24, _ rx: Double = 33, _ ry: Double = -24) { aim(.pawLx, lx); aim(.pawLy, ly); aim(.pawRx, rx); aim(.pawRy, ry) }
    func jump(_ v: Double) { vy = -v; air = true }

    func rest() {
        let m = Self.rest(mood)
        aim(.sy, m.sy); aim(.melt, m.melt); aim(.lid, m.lid)
        aim(.earL, m.ear.0); aim(.earR, m.ear.1); aim(.bendL, m.bend.0); aim(.bendR, m.bend.1)
        for p in [Part.lean, .rot, .px, .open, .foot, .squint, .lookX, .lookY] { aim(p, 0) }
        mouth = m.mouth; twitch = 0; paws()
    }
    private func snap() {
        for p in [Part.sy, .melt, .lid, .earL, .earR, .bendL, .bendR, .prop] { value[p.rawValue] = to[p.rawValue]; vel[p.rawValue] = 0 }
        for e in ears.indices { for i in 0..<Self.joints { ears[e].a[i] = earTarget(ears[e].side, i); ears[e].w[i] = 0 } }
    }

    /// `now` skips the movement between moods. `joy` is the happy jump on getting better.
    public func setMood(_ m: Mood, now: Bool = false, joy: Bool = true) {
        guard m != mood else { return }
        let worse = Self.rest(m).melt > Self.rest(mood).melt
        mood = m; doing = nil; isBraced = false; rest(); nextIdle = t + 1.6; bubble = 0; aim(.prop, 1)
        if now { snap(); return }
        value[Part.prop.rawValue] = 0
        kick(.sy, worse ? -2.6 : 3)
        if m == .healthy, joy, !calm { play(.binky) }
    }
    public func play(_ m: Move) { isBraced = false; rest(); doing = Doing(move: m) }
    /// A tap.
    public func poke() { play(mood == .sleeping ? .stir : mood == .verySick ? .peek : .boop) }
    /// Gets low and waits. It only kicks once told that the app has really closed.
    public func brace(side: Double) {
        self.side = side < 0 ? -1 : 1
        doing = nil; held = nil; rest(); isBraced = true
        aim(.lid, 0); aim(.sy, calm ? 0.88 : 0.6); aim(.melt, min(Self.rest(mood).melt, 0.2)); aim(.squint, 0.9)
        if !calm { aim(.lean, -0.3 * self.side); aim(.earL, 1.4); aim(.earR, 1.4) }
    }
    /// Nothing to kick after all.
    public func relax() { guard isBraced else { return }; isBraced = false; rest(); nextIdle = t + 2 }
    public func kick(side: Double) { self.side = side < 0 ? -1 : 1; play(.kick) }
    /// One small movement of its own, now.
    public func fidget() { isQuiet = false; if doing == nil, held == nil, !isBraced { nextIdle = t; blinkAt = t + 1 + rand() * 3 } }
    /// Nothing to look at any more.
    public func lookAhead() { if doing == nil, held == nil, !isBraced { aim(.lookX, 0); aim(.lookY, 0) } }
    /// For a picture: no idle movement or blink for the next few seconds.
    public func stayStill() { nextIdle = t + 5; blinkAt = t + 5 }
    /// Something landed on its head at this speed.
    func thud(_ speed: Double) { sinkV += speed * 0.0075; if speed > 300 { blink = 1 } }
    /// Grab the top of the bunny and pull, in drawing units.
    public func pull(_ d: Point) { held = Point(clamp(d.x, -190, 190), clamp(d.y, -190, 120)); doing = nil; isBraced = false }
    public func letGo() {
        guard let p = held else { return }
        held = nil; rest()
        if p.y < -90, Self.rest(mood).melt < 0.3 { jump(260) }
        nextIdle = t + 2
    }

    // MARK: - Time

    public func step(_ dt: Double) {
        let dt = min(dt, 0.05)
        guard dt > 0 else { return }
        let n = max(1, (dt * 240).rounded(.up))
        for _ in 0..<Int(n) { tick(dt / n) }
    }

    func earTarget(_ side: Double, _ i: Int) -> Double {
        let out = side < 0 ? self[.earL] : self[.earR], pushed = mix(out, max(out, 1.35), clamp(sink * 2, 0, 1))
        return side * (pushed + (side < 0 ? self[.bendL] : self[.bendR]) * Double(i))
    }

    private func tick(_ dt: Double) {
        t += dt
        if let h = held {
            aim(.sy, clamp(1 - h.y / 260, 0.55, 1.72)); aim(.lean, h.x / 230)
            aim(.squint, clamp((h * h).sum().squareRoot() / 130, 0, 1)); aim(.open, h.y < -110 ? 0.5 : 0)
        } else if let d = doing {
            let now = d.t + dt
            doing!.t = now
            if !perform(d.move, was: d.t, now) { doing = nil; rest(); nextIdle = t + 1.4 + rand() * 2.6 }
        } else if !calm, !isQuiet, !isBraced, t > nextIdle {
            let list = weight > 0 ? mood.idles.filter { $0 != .binky && $0 != .groom && $0 != .wave } : mood.idles     // hands full
            play(onlyIdle ?? list[min(Int(rand() * Double(list.count)), list.count - 1)])
        }
        if held == nil, doing == nil, !isBraced, let gaze { aim(.lookX, gaze.x); aim(.lookY, gaze.y) }
        for k in value.indices {
            let (stiff, damp) = Self.springs[k]
            vel[k] += (stiff * (to[k] - value[k]) - damp * vel[k]) * dt
            value[k] += vel[k] * dt
        }
        if weight > 0 || abs(sink) + abs(sinkV) > 1e-4 {
            sinkV += (230 * (weight - sink) - 13 * sinkV) * dt; sink += sinkV * dt
        }
        if air {
            vy += 3000 * dt; py += vy * dt
            if py >= 0 { py = 0; air = false; kick(.sy, -vy * 0.0062); puff(); vy = 0 }     // landing squash
        }
        for e in ears.indices { swing(&ears[e], dt) }
        blink = max(0, blink - dt * 7.5)
        if t > blinkAt, !isQuiet { blink = 1; blinkAt = t + (rand() < 0.2 ? 0.28 : 1.8 + rand() * 3.4) }
        if mood == .sleeping, doing == nil, held == nil, !isBraced {
            let p = t.truncatingRemainder(dividingBy: 4.6) / 4.6
            bubble = p < 0.8 ? 0.25 + 0.75 * abs(sin(t * 1.35)) * (0.4 + p) : max(0, bubble - dt * 9)
        } else { bubble = 0 }
        if !bits.isEmpty {
            for i in bits.indices { bits[i].t += dt; bits[i].at += bits[i].v * dt; bits[i].v.x *= 1 - 2 * dt }
            bits.removeAll { $0.t >= $0.life }
        }
    }

    /// A chain of angular springs, dragged about by however the head moves.
    private func swing(_ e: inout Ear, _ dt: Double) {
        let r = earRoot(e.side)
        defer { e.root = r }
        guard let root = e.root else { return }
        let v = (r - root) / dt, ax = clamp((v.x - e.speed.x) / dt, -9000, 9000), ay = clamp((v.y - e.speed.y) / dt, -9000, 9000)
        e.speed = v
        let base = earTarget(e.side, 0), bend = earTarget(e.side, 1) - base
        for i in 0..<Self.joints {
            let a = e.a[i], d = Double(i), k = 330 * (1 - d * 0.1), up = i > 0 ? e.a[i - 1] : a
            let drive = (-ax * cos(a) - ay * sin(a)) * (0.011 + d * 0.0035)
            e.w[i] += (k * (base + bend * d - a) + 260 * (up - a + (i > 0 ? bend : 0)) - (15 - d) * e.w[i] + drive * 4) * dt
        }
        for i in 0..<Self.joints {
            let a = e.a[i] + e.w[i] * dt
            e.a[i] = clamp(a, -3.5, 3.5)
            if a != e.a[i] { e.w[i] = 0 }
            guard i > 0 else { continue }
            let d = e.a[i] - e.a[i - 1] - bend, limit = 0.34
            if abs(d) > limit { e.a[i] = e.a[i - 1] + bend + (d < 0 ? -limit : limit); e.w[i] = mix(e.w[i], e.w[i - 1], 0.5) }
        }
    }

    private func puff() {
        guard !calm else { return }
        for d in [-1.0, 1] { for i in [0.0, 1] {
            bits.append(Bit(kind: .dust, at: Point(d * (135 + i * 18), -6 - i * 9), v: Point(d * (150 + i * 70), -40 - i * 30), r: 11 - i * 3, life: 0.42))
        } }
    }

    // MARK: - Where things are

    /// Bends a point of the resting drawing into the current pose.
    public func place(_ x: Double, _ y: Double) -> Point {
        let breath = Self.rest(mood).breath, sy = clamp(self[.sy] + sin(t * breath.1) * breath.0 - sink * 0.2, 0.4, 1.9)
        let up = clamp(-y / 250, -0.1, 1.2), melt = self[.melt]
        let X = x * pow(sy, -0.62) * (1 + melt * 0.3 * (1 - up * 0.75)) + self[.lean] * 120 * pow(max(0, up), 1.35)
        let Y = y * sy * (1 - melt * 0.36) + 105, c = cos(self[.rot]), n = sin(self[.rot])
        return Point(X * c - Y * n + self[.px], X * n + Y * c - 105 + py)
    }
    public func face(_ x: Double, _ y: Double, _ depth: Double = 1) -> Point {
        place(x + self[.lookX] * 15 * depth, y + self[.lookY] * 9 * depth)
    }
    func earRoot(_ side: Double) -> Point { place(side * 55 + (side > 0 ? 3 : 0), -214) }
    /// Points along the ear, root to tip.
    public func earChain(_ e: Ear) -> [Point] {
        let len = Self.segment * (e.side < 0 ? 1.03 : 0.98)
        var out = [e.root ?? earRoot(e.side)]
        for a in e.a { let p = out[out.count - 1]; out.append(Point(p.x + sin(a) * len, min(-15 + min(0, py), p.y - cos(a) * len))) }
        return out
    }
}
