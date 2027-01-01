import Foundation

/// Things that fall on the bunny's head and stay there, swaying. Same units as the bunny; y grows downwards.
/// This file is what can be done with them. How they move is in PileBody.swift.
public final class Pile {
    public enum Phase: Equatable, Sendable {
        /// Not dropped yet, then on the bunny.
        case waiting, stacked
        /// In the person's hand, then hanging in the air until they answer.
        case held, aside
        /// Kicked or thrown out, on its way to the edge.
        case flying
        /// Went by itself.
        case leaving
    }
    /// The edges things can hit, in the bunny's units. The floor is 0.
    public struct Room: Equatable, Sendable {
        public var left: Double
        public var right: Double
        public var top: Double
        public init(left: Double, right: Double, top: Double) {
            self.left = left
            self.right = right
            self.top = top
        }
    }
    /// Where something hit the edge. It fades by itself.
    public struct Crack: Identifiable, Sendable {
        public let id: Int
        public let at: Point
        public let rays: [[Point]]
        public internal(set) var age = 0.0
        public static let life = 1.7
        public var alpha: Double { min(1, max(0, Self.life - age) * 1.6) }
    }
    public struct Item: Identifiable, Sendable {
        public let id: String
        /// Half its side.
        public internal(set) var half: Double
        public internal(set) var share: Double
        public internal(set) var isBusy: Bool
        public internal(set) var at = Point(0, -900)
        public internal(set) var angle = 0.0
        public internal(set) var phase = Phase.waiting
        /// Seconds in this phase.
        public internal(set) var age = 0.0
        public internal(set) var landed = false
        var v = Point.zero
        var spin = 0.0
        /// How far off the middle it lies, and how crooked.
        var offset = 0.0
        var tilt = 0.0
        /// Seconds before it drops.
        var delay = 0.0
        /// Where the hand is, and the speed it was let go with.
        var goal = Point.zero
        var fling = Point.zero
        /// The `half` it is growing or shrinking to.
        var size = 0.0
        var hasHit = false
        var isFading = false
        /// 1 at full size; it shrinks away after hitting the edge.
        public internal(set) var scale = 1.0
        /// 1 is solid; it fades as it leaves.
        public var alpha: Double { phase == .leaving ? max(0, 1 - age / 0.6) : 1 }
    }
    public internal(set) var items: [Item] = []
    public internal(set) var cracks: [Crack] = []
    /// How hard the picture shakes, 0...1.
    public internal(set) var shake = 0.0
    public var room = Room(left: -600, right: 900, top: -900)
    /// Reduce Motion: no slow motion, shake or cracks, and things fade out where they are.
    public var calm = false
    var slowFor = 0.0
    /// How many cracks there have been, so that each looks different.
    var cracked = 0
    /// Slow motion right after the kick.
    public static let slowPace = 0.22
    public static let slowTime = 0.28
    public var pace: Double { slowFor > 0 ? Self.slowPace : 1 }
    /// True when something is off the pile, so it needs more space than the bunny does.
    public var isInTheAir: Bool {
        !cracks.isEmpty || items.contains { [.held, .aside, .flying].contains($0.phase) }
    }
    /// Where the bunny's head was at the last step.
    var supportWas: Point?
    var clock = 0.0

    public init() {}
    public var isEmpty: Bool { items.isEmpty }
    /// How heavily it sits on the bunny, 0...1.
    public var weight: Double {
        min(1, items.reduce(0) { $0 + ($1.phase == .stacked && $1.landed ? $1.share : 0) } / 0.6)
    }

    /// Area follows the share of the Mac it takes, within sizes that can be seen and still fit.
    public static func half(_ share: Double) -> Double { min(72, max(27, 72 * (share / 0.4).squareRoot())) }

    public typealias Thing = (id: String, share: Double, half: Double, isBusy: Bool)

    /// Biggest first, so it lands at the bottom.
    public func drop(_ things: [Thing], after delay: Double) {
        supportWas = nil
        items = things.enumerated().map { i, thing in Self.make(thing, i, delay: delay + Double(i) * 0.34) }
    }
    /// Number `i` of the pile. They lie a little crooked, left and right in turn.
    private static func make(_ thing: Thing, _ i: Int, delay: Double) -> Item {
        var it = Item(id: thing.id, half: thing.half, share: thing.share, isBusy: thing.isBusy)
        let side = i % 2 == 0 ? 1.0 : -1
        it.size = thing.half
        it.offset = i == 0 ? 0 : side * (8 + 9 * abs(noise(Double(i) * 1.7, 3)))
        it.tilt = side * (0.07 + 0.09 * abs(noise(Double(i) * 2.3, 8)))
        it.delay = delay
        it.at = Point(it.offset * 3, -900)
        it.angle = side * 0.6
        return it
    }
    /// A new reading: what is still there changes size in place, what is new drops on top,
    /// what is gone leaves.
    public func update(_ things: [Thing]) {
        for it in items where [.stacked, .waiting].contains(it.phase) {
            if !things.contains(where: { $0.id == it.id }) { remove(it.id) }
        }
        var fresh = 0
        for thing in things {
            let isThere = items.contains {
                $0.id == thing.id && $0.phase != .leaving && $0.phase != .flying
            }
            if isThere {
                change(thing.id) {
                    $0.size = thing.half
                    $0.share = thing.share
                    $0.isBusy = thing.isBusy
                }
            } else {
                items.append(Self.make(thing, items.count, delay: 0.2 + Double(fresh) * 0.34))
                fresh += 1
            }
        }
    }
    public func clear() {
        items = []
        cracks = []
        shake = 0
        slowFor = 0
    }

    // MARK: - In the hand

    /// What is under this point.
    public func hit(_ p: Point) -> String? {
        items.last {
            $0.phase == .stacked && $0.landed
                && abs(p.x - $0.at.x) < $0.half + 3 && abs(p.y - $0.at.y) < $0.half + 3
        }?.id
    }
    private func change(_ id: String, _ f: (inout Item) -> Void) {
        if let i = items.firstIndex(where: { $0.id == id }) { f(&items[i]) }
    }
    public func hold(_ id: String, at p: Point) {
        change(id) {
            $0.phase = .held
            $0.goal = p
        }
    }
    /// Faster than this, letting go counts as a throw.
    public static let throwSpeed = 650.0
    /// Lets go, at `speed` in units a second. True when it was thrown or pulled clear of the pile;
    /// it then freezes in the air until `putBack`, `sendOff` or `remove`.
    public func release(_ id: String, speed: Point = .zero) -> Bool {
        guard let it = items.first(where: { $0.id == id }), it.phase == .held else { return false }
        let isClear = abs(it.goal.x) > it.half + 95
        let isThrown = (speed * speed).sum().squareRoot() > Self.throwSpeed
        guard isClear || isThrown else {
            putBack(id)
            return false
        }
        let way = abs(speed.x) > 1 ? speed.x : it.goal.x
        change(id) {
            $0.phase = .aside
            $0.age = 0
            $0.v = .zero
            $0.fling = Point(
                abs(speed.x) < 500 ? (way < 0 ? -900 : 900) : clamp(speed.x, -2600, 2600),
                clamp(speed.y, -2200, 1500))
            // Where it can be seen.
            $0.at.x = clamp($0.at.x, room.left + $0.half, room.right - $0.half)
            $0.at.y = clamp($0.at.y, room.top + $0.half, -$0.half)
        }
        return true
    }
    // MARK: - On its way out

    /// The bunny kicks it off the pile, `side` 1 to the right. The rest is thrown up and drops back.
    /// Call this only when the app has really closed.
    public func kick(_ id: String, side: Double) {
        guard let it = items.first(where: { $0.id == id }), it.phase == .stacked else { return sendOff(id) }
        guard !calm else { return fade(id) }
        let side = side < 0 ? -1.0 : 1
        change(id) {
            $0.phase = .flying
            $0.age = 0
            $0.landed = false
            $0.at.x += side * $0.half * 1.5
            $0.v = Point(side * (1500 + (room.right - room.left) * 0.5), -760)
            $0.spin = 13 * side
        }
        for (n, i) in items.indices.filter({ items[$0].phase == .stacked }).enumerated() {
            items[i].v.y = -420 - 200 * abs(noise(Double(n) * 1.3, 5))
            items[i].landed = false
            items[i].spin += (n % 2 == 0 ? 3 : -3)
        }
        shake = max(shake, 0.35)
        slowFor = Self.slowTime
    }
    /// Lets something that hangs in the air fly on. Call this only when the app has really closed.
    public func sendOff(_ id: String) {
        guard let it = items.first(where: { $0.id == id }), [.aside, .held].contains(it.phase), !calm else {
            return fade(id)
        }
        change(id) {
            $0.phase = .flying
            $0.age = 0
            $0.v = $0.fling == .zero ? Point($0.at.x < 0 ? -900 : 900, 0) : $0.fling
            $0.spin = $0.v.x * 0.006
        }
    }
    private func fade(_ id: String) {
        change(id) {
            $0.phase = .leaving
            $0.age = 0
            $0.v = .zero
            $0.spin = 0
            $0.isFading = true
        }
    }
    /// Drops it on top again.
    public func putBack(_ id: String) {
        guard let i = items.firstIndex(where: { $0.id == id }),
            [.held, .aside].contains(items[i].phase)
        else { return }
        var it = items.remove(at: i)
        let top = items.filter { $0.phase == .stacked }.map { $0.at.y - $0.half }.min() ?? -250
        it.phase = .stacked
        it.landed = false
        it.v = .zero
        it.at.y = min(it.at.y, top - it.half - 60)
        items.append(it)
    }
    /// Gone, with nothing to see.
    public func forget(_ id: String) { items.removeAll { $0.id == id } }
    /// It went by itself. What was kicked keeps flying: macOS reports the closed app a moment after the kick.
    public func remove(_ id: String) {
        guard items.contains(where: { $0.id == id && $0.phase != .flying && $0.phase != .leaving })
        else { return }
        guard !calm else { return fade(id) }
        change(id) {
            $0.phase = .leaving
            $0.age = 0
            $0.v = Point($0.at.x < 0 ? -260 : 260, -620)
            $0.spin = $0.at.x < 0 ? -7 : 7
        }
    }
}
