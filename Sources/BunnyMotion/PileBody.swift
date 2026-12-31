import Foundation

/// How the things on the bunny move: falling, swaying, flying, and hitting the edge of the window.
extension Pile {
    /// Fastest movement, in drawing units a second. It decides how many pictures are drawn.
    public var speed: Double {
        let fastest = items.map(speed(of:)).max() ?? 0
        return fastest + (shake > 0 ? 200 : 0) + (cracks.isEmpty ? 0 : 40)
    }
    private func speed(of it: Item) -> Double {
        let hangsStill = it.phase == .aside && it.age > 3
        var speed = 0.0
        if it.phase != .waiting, !hangsStill {
            speed = max((it.v * it.v).sum().squareRoot(), abs(it.spin) * it.half)
        }
        if [.held, .leaving, .flying].contains(it.phase) { speed = max(speed, 200) }
        if abs(it.size - it.half) > 0.5 { speed = max(speed, 40) }
        return speed
    }
    public var isWaiting: Bool { items.contains { $0.phase == .waiting } }

    /// What an item rests on: the bunny's head, or the item below.
    struct Support {
        var top: Point
        var speed: Point
        var lean: Double
    }

    // MARK: - Time

    /// Call after `bunny.step(dt)`.
    public func step(_ dt: Double, on bunny: Bunny) {
        let dt = min(dt, 0.05)
        guard dt > 0 else { return }
        let head = bunny.place(0, -250)
        let left = bunny.place(-40, -246)
        let right = bunny.place(40, -246)
        let headWas = supportWas ?? head
        supportWas = head
        bunny.weight = weight
        shake = max(0, shake - dt * 2.6)
        for i in cracks.indices { cracks[i].age += dt }
        cracks.removeAll { $0.age >= Crack.life }
        guard !items.isEmpty else {
            slowFor = 0
            return
        }

        // Many short steps, so that fast things can't pass through each other.
        let steps = Int(max(1, (dt * 240).rounded(.up)))
        let real = dt / Double(steps)
        let slope = atan2(right.y - left.y, right.x - left.x)
        let headSpeed = (head - headWas) / dt
        for k in 1...steps {
            let h = real * pace
            slowFor = max(0, slowFor - real)
            clock += h
            var support = Support(
                top: headWas + (head - headWas) * (Double(k) / Double(steps)), speed: headSpeed, lean: slope)
            for i in items.indices {
                if items[i].size != items[i].half {
                    items[i].half += (items[i].size - items[i].half) * min(1, 5 * h)
                }
                move(i, h, on: &support, head: head, bunny)
            }
            items.removeAll { ($0.phase == .leaving && $0.age > 0.6) || $0.scale <= 0 }
        }
    }

    /// Moves one item on by `h` seconds. One that lies still becomes the support of the next.
    private func move(_ i: Int, _ h: Double, on support: inout Support, head: Point, _ bunny: Bunny) {
        switch items[i].phase {
        case .waiting:
            items[i].delay -= h
            if items[i].delay <= 0 {
                items[i].phase = .stacked
                items[i].at = Point(support.top.x + items[i].offset * 3, min(-760, support.top.y - 420))
                items[i].v = Point(0, 500)
            }
        case .stacked:
            fall(i, h, on: support, bunny)
            let it = items[i]
            if it.landed {
                // It leans a lot, but never slides off sideways.
                items[i].at.x = clamp(it.at.x, head.x - 190, head.x + 190)
                support.top = it.at + Point(sin(it.angle * 0.6), -cos(it.angle)) * it.half
                support.speed = it.v
                support.lean = clamp(it.angle * 0.6, -0.16, 0.16)
            }
        case .held:
            let was = items[i].at
            items[i].at += (items[i].goal - was) * min(1, 26 * h)
            items[i].v = (items[i].at - was) / h
            swing(i, h, to: clamp(items[i].v.x * 0.0006, -0.6, 0.6))
        case .aside:
            // Frozen, still turning a little, then quite still.
            items[i].age += h
            items[i].angle += 0.25 * exp(-items[i].age) * h * (items[i].fling.x < 0 ? -1 : 1)
        case .flying:
            items[i].age += h
            fly(i, h)
            if items[i].hasHit { items[i].scale = max(0, items[i].scale - 1.3 * h) } else { crash(i) }
        case .leaving:
            items[i].age += h
            if !items[i].isFading { fly(i, h) }
        }
    }

    private func fly(_ i: Int, _ h: Double) {
        items[i].v.y += 1500 * h
        items[i].at += items[i].v * h
        items[i].angle += items[i].spin * h
    }

    /// Turns like something on a spring, towards the angle `goal`.
    private func swing(_ i: Int, _ h: Double, to goal: Double) {
        items[i].spin += (190 * (goal - items[i].angle) - 11 * items[i].spin) * h
        items[i].angle += items[i].spin * h
    }

    // MARK: - Falling and lying

    private func fall(_ i: Int, _ h: Double, on support: Support, _ bunny: Bunny) {
        var it = items[i]
        it.v.y += 2600 * h
        /// How far it has sunk into what is below.
        let deep = it.at.y + it.half - support.top.y
        if deep > 0 {
            let hit = it.v.y - support.speed.y
            if !it.landed {
                it.landed = true
                // What it lands on feels it, all the way down to the bunny.
                let push = min(hit, 1400) * min(1, it.half / 60)
                for j in items.indices where j != i && items[j].phase == .stacked && items[j].landed {
                    items[j].v.y += push * 0.16
                    items[j].spin += (j % 2 == 0 ? 1 : -1) * push * 0.0016
                }
                bunny.thud(push)
            }
            it.v.y -= (5200 * min(deep, 14) + 52 * hit) * h
        }
        if deep > 26 {  // it never sinks right in
            it.at.y = support.top.y - it.half + 26
            it.v.y = min(it.v.y, support.speed.y)
        }

        // Close to the pile it is held firmly over the middle. In the air it only drifts there.
        let isNear = deep > -8
        let pull = (isNear ? 210 : 40) * (support.top.x + it.offset - it.at.x)
        let drag = (isNear ? 13 : 5) * (it.v.x - (isNear ? support.speed.x : 0))
        it.v.x += (pull - drag) * h
        if it.isBusy, isNear, !bunny.isQuiet {  // a hard-working app rattles
            it.v.x += sin(clock * 70) * 900 * h
            it.spin += sin(clock * 61) * 9 * h
        }
        it.v.y = max(it.v.y, -1100)  // flung, but not out of sight for long
        it.at += it.v * h
        items[i] = it

        let sway = clamp(it.v.x - support.speed.x, -300, 300) * 0.0007
        swing(i, h, to: isNear ? it.tilt + support.lean * 0.8 - sway : it.tilt * 3)
    }

    // MARK: - Hitting the edge

    /// Hitting the edge leaves a crack and sends it back, shrinking.
    private func crash(_ i: Int) {
        let it = items[i]
        let r = it.half
        if it.at.y + r > 0, it.v.y > 0 {  // bounces along the floor
            items[i].at.y = -r
            items[i].v.y *= -0.5
        }
        let hitsTop = it.at.y - r < room.top
        let hitsSide = it.at.x + r > room.right || it.at.x - r < room.left
        guard hitsTop || hitsSide || it.age > 6 else { return }
        items[i].hasHit = true
        items[i].v = Point(it.v.x * -0.25, hitsTop ? 200 : -500)
        items[i].spin *= -1.4

        let at =
            hitsTop
            ? Point(clamp(it.at.x, room.left, room.right), room.top)
            : Point(it.v.x < 0 ? room.left : room.right, clamp(it.at.y, room.top, 0))
        cracked += 1
        cracks.append(Crack(id: cracked, at: at, rays: Self.rays(from: at, seed: Double(cracked) * 3.7)))
        shake = 1
    }

    /// Eleven crooked lines all round, like a stone hitting glass.
    private static func rays(from at: Point, seed: Double) -> [[Point]] {
        (0..<11).map { k in
            let direction = Double(k) / 11 * 2 * .pi + noise(Double(k) * 1.9, seed) * 0.2
            var far = 0.0
            var ray = [at]
            for j in 1...4 {
                far += 35 + 19 * noise(Double(k * 5 + j) * 1.3, seed + 1)
                let turned = direction + 0.11 * noise(Double(k * 5 + j) * 1.7, seed + 2)
                ray.append(at + Point(cos(turned), sin(turned)) * far)
            }
            return ray
        }
    }
}
