import Foundation

/// Things that fall on the bunny's head and stay there, swaying. Same units as the bunny; y grows downwards.
public final class Pile {
    public enum Phase: Equatable, Sendable { case waiting, stacked, held, aside, leaving }
    public struct Item: Identifiable, Sendable {
        public let id: String
        public let half: Double          // half its side
        public let share: Double
        public let isBusy: Bool
        public internal(set) var at = Point(0, -900), angle = 0.0, phase = Phase.waiting, age = 0.0, landed = false
        var v = Point.zero, spin = 0.0, offset = 0.0, tilt = 0.0, delay = 0.0, goal = Point.zero
        /// 1 is solid; it fades as it leaves.
        public var alpha: Double { phase == .leaving ? max(0, 1 - age / 0.6) : 1 }
    }
    public private(set) var items: [Item] = []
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
            var it = Item(id: t.id, half: t.half, share: t.share, isBusy: t.isBusy)
            let side = i % 2 == 0 ? 1.0 : -1
            it.offset = i == 0 ? 0 : side * (8 + 9 * abs(noise(Double(i) * 1.7, 3)))
            it.tilt = side * (0.07 + 0.09 * abs(noise(Double(i) * 2.3, 8)))
            it.delay = delay + Double(i) * 0.34
            it.at = Point(it.offset * 3, -900); it.angle = side * 0.6
            return it
        }
    }
    public func clear() { items = [] }

    public func hit(_ p: Point) -> String? {
        items.last { $0.phase == .stacked && $0.landed && abs(p.x - $0.at.x) < $0.half + 3 && abs(p.y - $0.at.y) < $0.half + 3 }?.id
    }
    private func change(_ id: String, _ f: (inout Item) -> Void) { if let i = items.firstIndex(where: { $0.id == id }) { f(&items[i]) } }
    public func hold(_ id: String, at p: Point) { change(id) { $0.phase = .held; $0.goal = p } }
    /// Lets go. True when it was pulled clear of the pile; it then hangs there until `putBack` or `remove`.
    public func release(_ id: String) -> Bool {
        guard let it = items.first(where: { $0.id == id }), it.phase == .held else { return false }
        if abs(it.goal.x) > it.half + 95 { change(id) { $0.phase = .aside }; return true }
        putBack(id)
        return false
    }
    /// Drops it on top again.
    public func putBack(_ id: String) {
        guard let i = items.firstIndex(where: { $0.id == id }), [.held, .aside].contains(items[i].phase) else { return }
        var it = items.remove(at: i)
        let top = items.filter { $0.phase == .stacked }.map { $0.at.y - $0.half }.min() ?? -250
        it.phase = .stacked; it.landed = false; it.v = .zero
        it.at.y = min(it.at.y, top - it.half - 60)
        items.append(it)
    }
    public func remove(_ id: String) {
        change(id) { $0.phase = .leaving; $0.age = 0; $0.v = Point($0.at.x < 0 ? -260 : 260, -620); $0.spin = $0.at.x < 0 ? -7 : 7 }
    }

    /// Fastest movement, in drawing units a second.
    public var speed: Double {
        items.reduce(0) { s, i in max(s, i.phase == .waiting || i.phase == .aside ? 0 : max((i.v * i.v).sum().squareRoot(), abs(i.spin) * i.half), i.phase == .held || i.phase == .leaving ? 200 : 0) }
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
        guard !items.isEmpty else { return }
        let n = Int(max(1, (dt * 240).rounded(.up))), h = dt / Double(n)
        let slope = atan2(r.y - l.y, r.x - l.x), headV = (head - from) / dt
        for k in 1...n {
            clock += h
            var top = from + (head - from) * (Double(k) / Double(n)), topV = headV, lean = slope, below: Int?
            for i in items.indices {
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
                    items[i].v = .zero
                    swing(i, h, to: 0.12 * sin(items[i].age * 2.4))
                case .leaving:
                    items[i].age += h
                    items[i].v.y += 1500 * h; items[i].at += items[i].v * h; items[i].angle += items[i].spin * h
                }
            }
            items.removeAll { $0.phase == .leaving && $0.age > 0.6 }
        }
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
        if it.isBusy, near { it.v.x += sin(clock * 70) * 900 * h; it.spin += sin(clock * 61) * 9 * h }     // a hard-working app rattles
        it.v.y = max(it.v.y, -1100)         // flung, but not out of sight for long
        it.at += it.v * h
        items[i] = it
        swing(i, h, to: near ? it.tilt + lean * 0.8 - clamp(it.v.x - topV.x, -300, 300) * 0.0007 : it.tilt * 3)
    }
}
