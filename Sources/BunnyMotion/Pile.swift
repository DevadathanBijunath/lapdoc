import Foundation

/// Things that fall on the bunny's head and stay there, swaying. Same units as the bunny; y grows downwards.
public final class Pile {
    /// `aside` hangs in the air until the person answers. `flying` was kicked or thrown out and is on its way to the edge.
    public enum Phase: Equatable, Sendable { case waiting, stacked, held, aside, flying, leaving }
    /// The edges things can hit, in the bunny's units. The floor is 0.
    public struct Room: Equatable, Sendable {
        public var left, right, top: Double
        public init(left: Double, right: Double, top: Double) { self.left = left; self.right = right; self.top = top }
    }
    /// Where something hit the edge. It fades by itself.
    public struct Crack: Identifiable, Sendable {
        public let id: Int, at: Point, rays: [[Point]]
        public internal(set) var age = 0.0
        public static let life = 1.7
        public var alpha: Double { min(1, max(0, Self.life - age) * 1.6) }
    }
    public struct Item: Identifiable, Sendable {
        public let id: String
        public internal(set) var half: Double          // half its side
        public internal(set) var share: Double
        public internal(set) var isBusy: Bool
        public internal(set) var at = Point(0, -900), angle = 0.0, phase = Phase.waiting, age = 0.0, landed = false
        var v = Point.zero, spin = 0.0, offset = 0.0, tilt = 0.0, delay = 0.0, goal = Point.zero, fling = Point.zero, size = 0.0, hasHit = false, isFading = false
        /// 1 at full size; it shrinks away after hitting the edge.
        public internal(set) var scale = 1.0
        /// 1 is solid; it fades as it leaves.
        public var alpha: Double { phase == .leaving ? max(0, 1 - age / 0.6) : 1 }
    }
    public private(set) var items: [Item] = []
    public private(set) var cracks: [Crack] = []
    /// How hard the picture shakes, 0...1.
    public private(set) var shake = 0.0
    public var room = Room(left: -600, right: 900, top: -900)
    /// Reduce Motion: no slow motion, shake or cracks, and things fade out where they are.
    public var calm = false
    private var slowFor = 0.0, cracked = 0
    /// Slow motion right after the kick.
    public static let slowPace = 0.22, slowTime = 0.28
    public var pace: Double { slowFor > 0 ? Self.slowPace : 1 }
    /// True when something is off the pile, so it needs more space than the bunny does.
    public var isInTheAir: Bool { !cracks.isEmpty || items.contains { [.held, .aside, .flying].contains($0.phase) } }
    private var supportWas: Point?, clock = 0.0

    public init() {}
    public var isEmpty: Bool { items.isEmpty }
    /// How heavily it sits on the bunny, 0...1.
    public var weight: Double { min(1, items.reduce(0) { $0 + ($1.phase == .stacked && $1.landed ? $1.share : 0) } / 0.6) }

    /// Area follows the share of the Mac it takes, within sizes that can be seen and still fit.
    public static func half(_ share: Double) -> Double { min(72, max(27, 72 * (share / 0.4).squareRoot())) }

    /// Biggest first, so it lands at the bottom.
    public func drop(_ things: [(id: String, share: Double, half: Double, isBusy: Bool)], after delay: Double) {
        supportWas = nil
        items = things.enumerated().map { i, t in
            Self.make(t, i, delay)
        }
    }
    private static func make(_ t: (id: String, share: Double, half: Double, isBusy: Bool), _ i: Int, _ delay: Double) -> Item {
        var it = Item(id: t.id, half: t.half, share: t.share, isBusy: t.isBusy)
        let side = i % 2 == 0 ? 1.0 : -1
        it.size = t.half
        it.offset = i == 0 ? 0 : side * (8 + 9 * abs(noise(Double(i) * 1.7, 3)))
        it.tilt = side * (0.07 + 0.09 * abs(noise(Double(i) * 2.3, 8)))
        it.delay = delay + Double(i) * 0.34
        it.at = Point(it.offset * 3, -900); it.angle = side * 0.6
        return it
    }
    /// A new reading: what is still there changes size in place, what is new drops on top, what is gone leaves.
    public func update(_ things: [(id: String, share: Double, half: Double, isBusy: Bool)]) {
        for it in items where [.stacked, .waiting].contains(it.phase) && !things.contains(where: { $0.id == it.id }) { remove(it.id) }
        var fresh = 0
        for t in things {
            if items.contains(where: { $0.id == t.id && $0.phase != .leaving && $0.phase != .flying }) { change(t.id) { $0.size = t.half; $0.share = t.share; $0.isBusy = t.isBusy } }
            else {
                items.append({ var it = Self.make(t, items.count, 0); it.delay = 0.2 + Double(fresh) * 0.34; return it }())
                fresh += 1
            }
        }
    }
    public func clear() { items = []; cracks = []; shake = 0; slowFor = 0 }

    public func hit(_ p: Point) -> String? {
        items.last { $0.phase == .stacked && $0.landed && abs(p.x - $0.at.x) < $0.half + 3 && abs(p.y - $0.at.y) < $0.half + 3 }?.id
    }
    private func change(_ id: String, _ f: (inout Item) -> Void) { if let i = items.firstIndex(where: { $0.id == id }) { f(&items[i]) } }
    public func hold(_ id: String, at p: Point) { change(id) { $0.phase = .held; $0.goal = p } }
    /// Faster than this, letting go counts as a throw.
    public static let throwSpeed = 650.0
    /// Lets go, at `speed` in units a second. True when it was thrown or pulled clear of the pile;
    /// it then freezes in the air until `putBack`, `sendOff` or `remove`.
    public func release(_ id: String, speed: Point = .zero) -> Bool {
        guard let it = items.first(where: { $0.id == id }), it.phase == .held else { return false }
        guard abs(it.goal.x) > it.half + 95 || (speed * speed).sum().squareRoot() > Self.throwSpeed else { putBack(id); return false }
        let way = abs(speed.x) > 1 ? speed.x : it.goal.x
        change(id) {
            $0.phase = .aside; $0.age = 0; $0.v = .zero
            $0.fling = Point(abs(speed.x) < 500 ? (way < 0 ? -900 : 900) : clamp(speed.x, -2600, 2600), clamp(speed.y, -2200, 1500))
            $0.at.x = clamp($0.at.x, room.left + $0.half, room.right - $0.half); $0.at.y = clamp($0.at.y, room.top + $0.half, -$0.half)   // where it can be seen
        }
        return true
    }
    /// The bunny kicks it off the pile, `side` 1 to the right. The rest is thrown up and drops back.
    /// Call this only when the app has really closed.
    public func kick(_ id: String, side: Double) {
        guard let it = items.first(where: { $0.id == id }), it.phase == .stacked else { return sendOff(id) }
        guard !calm else { return fade(id) }
        let side = side < 0 ? -1.0 : 1
        change(id) {
            $0.phase = .flying; $0.age = 0; $0.landed = false
            $0.at.x += side * $0.half * 1.5; $0.v = Point(side * (1500 + (room.right - room.left) * 0.5), -760); $0.spin = 13 * side
        }
        for (n, i) in items.indices.filter({ items[$0].phase == .stacked }).enumerated() {
            items[i].v.y = -420 - 200 * abs(noise(Double(n) * 1.3, 5)); items[i].landed = false; items[i].spin += (n % 2 == 0 ? 3 : -3)
        }
        shake = max(shake, 0.35); slowFor = Self.slowTime
    }
    /// Lets something that hangs in the air fly on. Call this only when the app has really closed.
    public func sendOff(_ id: String) {
        guard let it = items.first(where: { $0.id == id }), [.aside, .held].contains(it.phase), !calm else { return fade(id) }
        change(id) { $0.phase = .flying; $0.age = 0; $0.v = $0.fling == .zero ? Point($0.at.x < 0 ? -900 : 900, 0) : $0.fling; $0.spin = $0.v.x * 0.006 }
    }
    private func fade(_ id: String) { change(id) { $0.phase = .leaving; $0.age = 0; $0.v = .zero; $0.spin = 0; $0.isFading = true } }
    /// Drops it on top again.
    public func putBack(_ id: String) {
        guard let i = items.firstIndex(where: { $0.id == id }), [.held, .aside].contains(items[i].phase) else { return }
        var it = items.remove(at: i)
        let top = items.filter { $0.phase == .stacked }.map { $0.at.y - $0.half }.min() ?? -250
        it.phase = .stacked; it.landed = false; it.v = .zero
        it.at.y = min(it.at.y, top - it.half - 60)
        items.append(it)
    }
    /// Gone, with nothing to see.
    public func forget(_ id: String) { items.removeAll { $0.id == id } }
    /// It went by itself. What was kicked keeps flying: macOS reports the closed app a moment after the kick.
    public func remove(_ id: String) {
        guard items.contains(where: { $0.id == id && $0.phase != .flying && $0.phase != .leaving }) else { return }
        guard !calm else { return fade(id) }
        change(id) { $0.phase = .leaving; $0.age = 0; $0.v = Point($0.at.x < 0 ? -260 : 260, -620); $0.spin = $0.at.x < 0 ? -7 : 7 }
    }

    /// Fastest movement, in drawing units a second.
    public var speed: Double {
        items.reduce(0) { s, i in max(s, i.phase == .waiting || (i.phase == .aside && i.age > 3) ? 0 : max((i.v * i.v).sum().squareRoot(), abs(i.spin) * i.half), i.phase == .held || i.phase == .leaving || i.phase == .flying ? 200 : 0, abs(i.size - i.half) > 0.5 ? 40 : 0) } + (shake > 0 ? 200 : 0) + (cracks.isEmpty ? 0 : 40)
    }
    public var isWaiting: Bool { items.contains { $0.phase == .waiting } }

    /// Call after `bunny.step(dt)`.
    public func step(_ dt: Double, on bunny: Bunny) {
        let dt = min(dt, 0.05)
        guard dt > 0 else { return }
        let head = bunny.place(0, -250), l = bunny.place(-40, -246), r = bunny.place(40, -246)
        let from = supportWas ?? head
        supportWas = head
        bunny.weight = weight
        shake = max(0, shake - dt * 2.6)
        for i in cracks.indices { cracks[i].age += dt }
        cracks.removeAll { $0.age >= Crack.life }
        guard !items.isEmpty else { slowFor = 0; return }
        let n = Int(max(1, (dt * 240).rounded(.up))), real = dt / Double(n)
        let slope = atan2(r.y - l.y, r.x - l.x), headV = (head - from) / dt
        for k in 1...n {
            let h = real * pace
            slowFor = max(0, slowFor - real)
            clock += h
            var top = from + (head - from) * (Double(k) / Double(n)), topV = headV, lean = slope, below: Int?
            for i in items.indices {
                if items[i].size != items[i].half { items[i].half += (items[i].size - items[i].half) * min(1, 5 * h) }
                switch items[i].phase {
                case .waiting:
                    items[i].delay -= h
                    if items[i].delay <= 0 {
                        items[i].phase = .stacked
                        items[i].at = Point(top.x + items[i].offset * 3, min(-760, top.y - 420)); items[i].v = Point(0, 500)
                    }
                case .stacked:
                    fall(i, h, top: top, topV: topV, lean: lean, below: below, bunny)
                    let it = items[i]
                    if it.landed {
                        items[i].at.x = clamp(it.at.x, head.x - 190, head.x + 190)     // leans a lot, never sideways off
                        top = it.at + Point(sin(it.angle * 0.6), -cos(it.angle)) * it.half
                        topV = it.v; lean = clamp(it.angle * 0.6, -0.16, 0.16); below = i
                    }
                case .held:
                    let was = items[i].at
                    items[i].at += (items[i].goal - was) * min(1, 26 * h)
                    items[i].v = (items[i].at - was) / h
                    swing(i, h, to: clamp(items[i].v.x * 0.0006, -0.6, 0.6))
                case .aside:
                    items[i].age += h
                    items[i].angle += 0.25 * exp(-items[i].age) * h * (items[i].fling.x < 0 ? -1 : 1)     // frozen, still turning a little, then quite still
                case .flying:
                    items[i].age += h
                    items[i].v.y += 1500 * h; items[i].at += items[i].v * h; items[i].angle += items[i].spin * h
                    if items[i].hasHit { items[i].scale = max(0, items[i].scale - 1.3 * h) } else { crash(i) }
                case .leaving:
                    items[i].age += h
                    if items[i].isFading { continue }
                    items[i].v.y += 1500 * h; items[i].at += items[i].v * h; items[i].angle += items[i].spin * h
                }
            }
            items.removeAll { ($0.phase == .leaving && $0.age > 0.6) || $0.scale <= 0 }
        }
    }

    /// Hitting the edge leaves a crack and sends it back, shrinking.
    private func crash(_ i: Int) {
        let it = items[i], r = it.half
        if it.at.y + r > 0, it.v.y > 0 { items[i].at.y = -r; items[i].v.y *= -0.5 }      // bounces along the floor
        guard it.at.x + r > room.right || it.at.x - r < room.left || it.at.y - r < room.top || it.age > 6 else { return }
        let at = it.at.y - r < room.top ? Point(clamp(it.at.x, room.left, room.right), room.top) : Point(it.v.x < 0 ? room.left : room.right, clamp(it.at.y, room.top, 0))
        items[i].hasHit = true
        items[i].v = Point(it.v.x * -0.25, it.at.y - r < room.top ? 200 : -500); items[i].spin *= -1.4
        cracked += 1
        let seed = Double(cracked) * 3.7
        let rays = (0..<11).map { k -> [Point] in
            let a = Double(k) / 11 * 2 * .pi + noise(Double(k) * 1.9, seed) * 0.2
            var far = 0.0, ray = [at]
            for j in 1...4 { far += 35 + 19 * noise(Double(k * 5 + j) * 1.3, seed + 1); let b = a + 0.11 * noise(Double(k * 5 + j) * 1.7, seed + 2); ray.append(at + Point(cos(b), sin(b)) * far) }
            return ray
        }
        cracks.append(Crack(id: cracked, at: at, rays: rays)); shake = 1
    }

    private func swing(_ i: Int, _ h: Double, to goal: Double) {
        items[i].spin += (190 * (goal - items[i].angle) - 11 * items[i].spin) * h
        items[i].angle += items[i].spin * h
    }

    private func fall(_ i: Int, _ h: Double, top: Point, topV: Point, lean: Double, below: Int?, _ bunny: Bunny) {
        var it = items[i]
        it.v.y += 2600 * h
        let deep = it.at.y + it.half - top.y
        if deep > 0 {
            let hit = it.v.y - topV.y
            if !it.landed {
                it.landed = true
                // what it lands on feels it, all the way down to the bunny
                let push = min(hit, 1400) * min(1, it.half / 60)
                for j in items.indices where j != i && items[j].phase == .stacked && items[j].landed { items[j].v.y += push * 0.16; items[j].spin += (j % 2 == 0 ? 1 : -1) * push * 0.0016 }
                bunny.thud(push)
            }
            it.v.y -= (5200 * min(deep, 14) + 52 * hit) * h
        }
        if deep > 26 { it.at.y = top.y - it.half + 26; it.v.y = min(it.v.y, topV.y) }      // never sinks right in
        let near = deep > -8
        it.v.x += ((near ? 210 : 40) * (top.x + it.offset - it.at.x) - (near ? 13 : 5) * (it.v.x - (near ? topV.x : 0))) * h
        if it.isBusy, near, !bunny.isQuiet { it.v.x += sin(clock * 70) * 900 * h; it.spin += sin(clock * 61) * 9 * h }     // a hard-working app rattles
        it.v.y = max(it.v.y, -1100)         // flung, but not out of sight for long
        it.at += it.v * h
        items[i] = it
        swing(i, h, to: near ? it.tilt + lean * 0.8 - clamp(it.v.x - topV.x, -300, 300) * 0.0007 : it.tilt * 3)
    }
}
