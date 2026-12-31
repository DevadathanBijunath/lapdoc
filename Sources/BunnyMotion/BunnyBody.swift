import Foundation

/// How the bunny's body moves: springs for the parts, a physical chain for each ear, and where a point of
/// the resting drawing ends up.
extension Bunny {

    // MARK: - Time

    public func step(_ dt: Double) {
        let dt = min(dt, 0.05)
        guard dt > 0 else { return }
        let n = max(1, (dt * 240).rounded(.up))
        for _ in 0..<Int(n) { tick(dt / n) }
    }

    /// Where joint `i` wants to be. Things on its head push the ears out.
    func earTarget(_ side: Double, _ i: Int) -> Double {
        let out = side < 0 ? self[.earL] : self[.earR]
        let pushed = mix(out, max(out, 1.35), clamp(sink * 2, 0, 1))
        return side * (pushed + (side < 0 ? self[.bendL] : self[.bendR]) * Double(i))
    }

    private func tick(_ dt: Double) {
        t += dt
        act(dt)
        if held == nil, doing == nil, !isBraced, let gaze {
            aim(.lookX, gaze.x)
            aim(.lookY, gaze.y)
        }
        for k in value.indices {
            let (stiff, damp) = Self.springs[k]
            vel[k] += (stiff * (to[k] - value[k]) - damp * vel[k]) * dt
            value[k] += vel[k] * dt
        }
        if weight > 0 || abs(sink) + abs(sinkV) > 1e-4 {
            sinkV += (230 * (weight - sink) - 13 * sinkV) * dt
            sink += sinkV * dt
        }
        if air { fall(dt) }
        for e in ears.indices { swing(&ears[e], dt) }
        breatheAndBlink(dt)
        moveBits(dt)
    }

    /// Being pulled comes first, then the movement it is in, then something of its own.
    private func act(_ dt: Double) {
        if let h = held {
            aim(.sy, clamp(1 - h.y / 260, 0.55, 1.72))
            aim(.lean, h.x / 230)
            aim(.squint, clamp((h * h).sum().squareRoot() / 130, 0, 1))
            aim(.open, h.y < -110 ? 0.5 : 0)
        } else if let d = doing {
            let now = d.t + dt
            doing!.t = now
            if !perform(d.move, was: d.t, now) {
                doing = nil
                rest()
                nextIdle = t + 1.4 + rand() * 2.6
            }
        } else if !calm, !isQuiet, !isBraced, t > nextIdle {
            // With things on its head it has no paws free for these.
            let moves =
                weight > 0 ? mood.idles.filter { ![.binky, .groom, .wave].contains($0) } : mood.idles
            play(onlyIdle ?? moves[min(Int(rand() * Double(moves.count)), moves.count - 1)])
        }
    }

    private func fall(_ dt: Double) {
        vy += 3000 * dt
        py += vy * dt
        guard py >= 0 else { return }
        // Landed: it squashes, as hard as it fell.
        py = 0
        air = false
        kick(.sy, -vy * 0.0062)
        puff()
        vy = 0
    }

    private func breatheAndBlink(_ dt: Double) {
        blink = max(0, blink - dt * 7.5)
        if t > blinkAt, !isQuiet {
            blink = 1
            blinkAt = t + (rand() < 0.2 ? 0.28 : 1.8 + rand() * 3.4)  // now and then twice
        }
        if mood == .sleeping, doing == nil, held == nil, !isBraced {
            // The bubble at its nose grows and shrinks, and pops near the end of each round.
            let p = t.truncatingRemainder(dividingBy: 4.6) / 4.6
            bubble = p < 0.8 ? 0.25 + 0.75 * abs(sin(t * 1.35)) * (0.4 + p) : max(0, bubble - dt * 9)
        } else {
            bubble = 0
        }
    }

    private func moveBits(_ dt: Double) {
        for i in bits.indices {
            bits[i].t += dt
            bits[i].at += bits[i].v * dt
            bits[i].v.x *= 1 - 2 * dt
        }
        bits.removeAll { $0.t >= $0.life }
    }

    // MARK: - Ears

    /// A chain of springy joints, dragged about by however the head moves.
    private func swing(_ e: inout Ear, _ dt: Double) {
        let root = earRoot(e.side)
        defer { e.root = root }
        guard let was = e.root else { return }
        let v = (root - was) / dt
        let ax = clamp((v.x - e.speed.x) / dt, -9000, 9000)
        let ay = clamp((v.y - e.speed.y) / dt, -9000, 9000)
        e.speed = v
        let base = earTarget(e.side, 0)
        let bend = earTarget(e.side, 1) - base
        for i in 0..<Self.joints {
            let a = e.a[i]
            let d = Double(i)
            let above = i > 0 ? e.a[i - 1] : a
            let toRest = 330 * (1 - d * 0.1) * (base + bend * d - a)
            let toNeighbour = 260 * (above - a + (i > 0 ? bend : 0))
            let drag = (15 - d) * e.w[i]
            let drive = (-ax * cos(a) - ay * sin(a)) * (0.011 + d * 0.0035)
            e.w[i] += (toRest + toNeighbour - drag + drive * 4) * dt
        }
        for i in 0..<Self.joints {
            let a = e.a[i] + e.w[i] * dt
            e.a[i] = clamp(a, -3.5, 3.5)
            if a != e.a[i] { e.w[i] = 0 }
            guard i > 0 else { continue }
            // Neighbouring joints can only differ so much, or the ear would fold.
            let d = e.a[i] - e.a[i - 1] - bend
            let limit = 0.34
            if abs(d) > limit {
                e.a[i] = e.a[i - 1] + bend + (d < 0 ? -limit : limit)
                e.w[i] = mix(e.w[i], e.w[i - 1], 0.5)
            }
        }
    }

    /// Dust on both sides when it lands.
    private func puff() {
        guard !calm else { return }
        for side in [-1.0, 1] {
            for i in [0.0, 1] {
                let dust = Bit(
                    kind: .dust, at: Point(side * (135 + i * 18), -6 - i * 9),
                    v: Point(side * (150 + i * 70), -40 - i * 30), r: 11 - i * 3, life: 0.42)
                bits.append(dust)
            }
        }
    }

    // MARK: - Where things are

    /// Bends a point of the resting drawing into the current pose.
    public func place(_ x: Double, _ y: Double) -> Point {
        let breath = Self.rest(mood).breath
        let sy = clamp(self[.sy] + sin(t * breath.1) * breath.0 - sink * 0.2, 0.4, 1.9)
        let up = clamp(-y / 250, -0.1, 1.2)
        let melt = self[.melt]
        let wide = x * pow(sy, -0.62) * (1 + melt * 0.3 * (1 - up * 0.75))
        let X = wide + self[.lean] * 120 * pow(max(0, up), 1.35)
        let Y = y * sy * (1 - melt * 0.36) + 105
        let c = cos(self[.rot])
        let n = sin(self[.rot])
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
        for a in e.a {
            let p = out[out.count - 1]
            out.append(Point(p.x + sin(a) * len, min(-15 + min(0, py), p.y - cos(a) * len)))
        }
        return out
    }
}
