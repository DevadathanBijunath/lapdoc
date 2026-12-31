import Foundation

/// The bunny: its mood, and what it can be told to do. Only maths, no drawing.
///
/// Every part of it moves on a spring. `aim` sets where a part should go, and BunnyBody.swift moves it
/// there bit by bit. A port of `bunny.js`: the numbers are the same, and `golden.json` checks that.
public final class Bunny {
    public enum Mood: String, CaseIterable, Sendable { case healthy, tired, sick, verySick, sleeping }
    public enum Mouth: Sendable { case cat, flat, wobble, small, yawn }

    /// Everything that moves on a spring. The names are the ones in `bunny.js`.
    public enum Part: Int, CaseIterable, Sendable {
        /// The body: how tall it stands (1 is normal), leaning, turning, moving sideways, sinking flat.
        case sy, lean, rot, px, melt
        /// The face: how closed the eyes are, where they look, how open the mouth is.
        case lid, lookX, lookY, open
        case pawLx, pawLy, pawRx, pawRy, foot
        /// The angle and the curl of each ear.
        case earL, earR, bendL, bendR
        /// Eyes pressed shut, and how big the thing it holds has grown.
        case squint, prop
    }
    struct Rest {
        var sy: Double
        var ear: (Double, Double)
        var bend: (Double, Double)
        var lid: Double
        var melt: Double
        var mouth: Mouth
        /// How deep it breathes, and how fast.
        var breath: (Double, Double)
    }

    /// Rest pose for each mood. Ear angle: 0 is straight up, positive falls outwards.
    static func rest(_ m: Mood) -> Rest {
        switch m {
        case .healthy:
            Rest(
                sy: 1, ear: (0.16, 0.10), bend: (0.02, 0.13), lid: 0, melt: 0, mouth: .cat,
                breath: (0.012, 3.2))
        case .tired:
            Rest(
                sy: 0.96, ear: (0.7, 1.0), bend: (0.2, 0.3), lid: 0.52, melt: 0.12, mouth: .flat,
                breath: (0.018, 2.0))
        case .sick:
            Rest(
                sy: 0.94, ear: (1.55, 1.75), bend: (0.3, 0.27), lid: 0.22, melt: 0.2, mouth: .wobble,
                breath: (0.016, 2.6))
        case .verySick:
            Rest(
                sy: 0.86, ear: (1.75, 1.85), bend: (0.17, 0.14), lid: 0.72, melt: 0.95, mouth: .flat,
                breath: (0.03, 1.5))
        case .sleeping:
            Rest(
                sy: 0.88, ear: (1.65, 1.8), bend: (0.27, 0.24), lid: 1, melt: 0.4, mouth: .small,
                breath: (0.035, 1.35))
        }
    }
    /// Stiffness and damping, in the order of `Part`.
    static let springs: [(Double, Double)] = [
        (260, 13), (120, 10), (190, 16), (90, 15), (40, 11), (420, 34), (70, 14), (70, 14), (300, 22),
        (220, 18), (220, 18), (220, 18), (220, 18), (260, 16), (60, 11), (60, 11), (60, 11), (60, 11),
        (260, 24), (120, 12),
    ]
    static let joints = 6
    static let segment = 27.0

    public struct Ear {
        /// -1 is the left one, 1 the right one.
        public let side: Double
        /// The angle of each joint, and how fast it turns.
        public var a: [Double]
        var w = [Double](repeating: 0, count: joints)
        var root: Point?
        var speed = Point.zero
    }
    public struct Bit {
        public enum Kind: Sendable { case dust, line }
        public var kind: Kind
        public var at: Point
        public var v: Point
        public var r = 0.0
        public var t = 0.0
        public var life: Double
    }
    struct Doing {
        var move: Move
        var t = 0.0
    }

    /// No movements of its own and no wobbling lines, for people who turn on Reduce Motion.
    public var calm: Bool
    /// Comes to rest: no blinks or movements of its own until something happens.
    public var isQuiet = false
    /// When set, this is the only thing it does by itself.
    public var onlyIdle: Move?
    /// Where it looks, -1...1 each way.
    public var gaze: Point?
    public internal(set) var mood: Mood
    public internal(set) var mouth = Mouth.cat
    /// Its own clock, in seconds.
    public internal(set) var t = 0.0
    /// How high it is, and whether it is jumping. Up is below zero.
    public internal(set) var py = 0.0
    public internal(set) var air = false
    /// 1 is shut.
    public internal(set) var blink = 0.0
    public internal(set) var bubble = 0.0
    public internal(set) var twitch = 0.0
    public internal(set) var ears: [Ear]
    /// Dust and sneeze lines.
    public internal(set) var bits: [Bit] = []
    /// What is on its head, 0...1. It sinks under it and its ears get pushed out.
    public var weight = 0.0
    var sink = 0.0
    var sinkV = 0.0
    var blinkAt = 1.5
    var nextIdle = 2.0
    var value = [Double](repeating: 0, count: Part.allCases.count)
    /// Speeds, and where each part is going. All in the order of `Part`.
    var vel = [Double](repeating: 0, count: Part.allCases.count)
    var to = [Double](repeating: 0, count: Part.allCases.count)
    var vy = 0.0
    var hopDir = 1.0
    var doing: Doing?
    var held: Point?
    let rand: () -> Double

    public init(
        mood: Mood = .healthy, calm: Bool = false, rand: @escaping () -> Double = { Double.random(in: 0..<1) }
    ) {
        self.mood = mood
        self.calm = calm
        self.rand = rand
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
        if doing != nil || blink > 0 || !bits.isEmpty || fastest > 6 { return 30 }
        return 10  // plenty for breathing
    }
    /// Speed of the fastest part, in drawing units a second.
    private var fastest: Double {
        let part = zip(vel, Self.scale).map { abs($0) * $1 }.max() ?? 0
        let ear = ears.flatMap(\.w).map(abs).max() ?? 0
        return max(part, ear * 25)
    }
    /// Roughly how many drawing units one unit of each part moves things.
    static let scale: [Double] = [
        250, 120, 150, 1, 100, 30, 15, 9, 30, 1, 1, 1, 1, 26, 60, 60, 60, 60, 15, 90,
    ]

    func aim(_ p: Part, _ v: Double) { to[p.rawValue] = v }
    func nudge(_ p: Part, _ v: Double) { to[p.rawValue] += v }
    func kick(_ p: Part, _ v: Double) { vel[p.rawValue] += v }
    func paws(_ lx: Double = -31, _ ly: Double = -24, _ rx: Double = 33, _ ry: Double = -24) {
        aim(.pawLx, lx)
        aim(.pawLy, ly)
        aim(.pawRx, rx)
        aim(.pawRy, ry)
    }
    func jump(_ v: Double) {
        vy = -v
        air = true
    }

    func rest() {
        let m = Self.rest(mood)
        aim(.sy, m.sy)
        aim(.melt, m.melt)
        aim(.lid, m.lid)
        aim(.earL, m.ear.0)
        aim(.earR, m.ear.1)
        aim(.bendL, m.bend.0)
        aim(.bendR, m.bend.1)
        for p in [Part.lean, .rot, .px, .open, .foot, .squint, .lookX, .lookY] { aim(p, 0) }
        mouth = m.mouth
        twitch = 0
        paws()
    }
    private func snap() {
        for p in [Part.sy, .melt, .lid, .earL, .earR, .bendL, .bendR, .prop] {
            value[p.rawValue] = to[p.rawValue]
            vel[p.rawValue] = 0
        }
        for e in ears.indices {
            for i in 0..<Self.joints {
                ears[e].a[i] = earTarget(ears[e].side, i)
                ears[e].w[i] = 0
            }
        }
    }

    /// `now` skips the movement between moods. `joy` is the happy jump on getting better.
    public func setMood(_ m: Mood, now: Bool = false, joy: Bool = true) {
        guard m != mood else { return }
        let worse = Self.rest(m).melt > Self.rest(mood).melt
        mood = m
        doing = nil
        isBraced = false
        rest()
        nextIdle = t + 1.6
        bubble = 0
        aim(.prop, 1)
        if now {
            snap()
            return
        }
        value[Part.prop.rawValue] = 0
        kick(.sy, worse ? -2.6 : 3)
        if m == .healthy, joy, !calm { play(.binky) }
    }
    public func play(_ m: Move) {
        isBraced = false
        rest()
        doing = Doing(move: m)
    }
    /// A tap.
    public func poke() { play(mood == .sleeping ? .stir : mood == .verySick ? .peek : .boop) }
    /// Gets low and waits. It only kicks once told that the app has really closed.
    public func brace(side: Double) {
        self.side = side < 0 ? -1 : 1
        doing = nil
        held = nil
        rest()
        isBraced = true
        aim(.lid, 0)
        aim(.sy, calm ? 0.88 : 0.6)
        aim(.melt, min(Self.rest(mood).melt, 0.2))
        aim(.squint, 0.9)
        if !calm {
            aim(.lean, -0.3 * self.side)
            aim(.earL, 1.4)
            aim(.earR, 1.4)
        }
    }
    /// Nothing to kick after all.
    public func relax() {
        guard isBraced else { return }
        isBraced = false
        rest()
        nextIdle = t + 2
    }
    public func kick(side: Double) {
        self.side = side < 0 ? -1 : 1
        play(.kick)
    }
    /// One small movement of its own, now.
    public func fidget() {
        isQuiet = false
        if doing == nil, held == nil, !isBraced {
            nextIdle = t
            blinkAt = t + 1 + rand() * 3
        }
    }
    /// Nothing to look at any more.
    public func lookAhead() {
        if doing == nil, held == nil, !isBraced {
            aim(.lookX, 0)
            aim(.lookY, 0)
        }
    }
    /// For a picture: no idle movement or blink for the next few seconds.
    public func stayStill() {
        nextIdle = t + 5
        blinkAt = t + 5
    }
    /// Something landed on its head at this speed.
    func thud(_ speed: Double) {
        sinkV += speed * 0.0075
        if speed > 300 { blink = 1 }
    }
    /// Grab the top of the bunny and pull, in drawing units.
    public func pull(_ d: Point) {
        held = Point(clamp(d.x, -190, 190), clamp(d.y, -190, 120))
        doing = nil
        isBraced = false
    }
    public func letGo() {
        guard let p = held else { return }
        held = nil
        rest()
        if p.y < -90, Self.rest(mood).melt < 0.3 { jump(260) }
        nextIdle = t + 2
    }
}
