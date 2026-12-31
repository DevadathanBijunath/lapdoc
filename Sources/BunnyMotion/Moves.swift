import Foundation

/// Everything the bunny can do.
public enum Move: String, CaseIterable, Sendable {
    case binky, hop, look, earFlick, groom, thump, boop, wave, yawn, nod, sneeze, shiver, peek, sigh, stir,
        dream, kick
}

extension Bunny.Mood {
    /// What it does by itself in each mood.
    var idles: [Move] {
        switch self {
        case .healthy: [.look, .earFlick, .groom, .hop, .binky, .thump, .wave]
        case .tired: [.yawn, .nod, .nod, .earFlick]
        case .sick: [.sneeze, .shiver, .look]
        case .verySick: [.sigh, .peek]
        case .sleeping: [.dream, .stir]
        }
    }
}

extension Bunny {
    /// Every movement is a small script: at some moments it aims parts of the body somewhere new, and the
    /// springs do the rest. This runs whatever falls between `was` and `t`, in seconds since it began.
    /// Returns false when it is finished.
    func perform(_ move: Move, was: Double, _ t: Double) -> Bool {
        /// True once, when this moment passes.
        func at(_ moment: Double) -> Bool { was <= moment && t > moment }
        switch move {
        case .binky:  // the happy twisting jump real rabbits do
            if at(0) {
                aim(.sy, 0.66)
                aim(.earL, 0.5)
                aim(.earR, 0.5)
                aim(.lookY, 0.5)
            }
            if at(0.24) {
                aim(.sy, 1.16)
                jump(860)
                mouth = .cat
                aim(.open, 1)
                aim(.rot, 0.5)
                aim(.lean, 0.3)
                paws(-66, -70, 70, -78)
            }
            if at(0.46) {
                aim(.rot, -0.36)
                aim(.lean, -0.35)
            }
            if at(0.66) {
                aim(.rot, 0)
                aim(.lean, 0)
                aim(.sy, 1)
            }
            if at(0.95) { aim(.sy, 0.8) }
            if at(1.08) {
                aim(.sy, 1.06)
                jump(430)
                paws()
            }
            if at(1.4) {
                aim(.sy, 1)
                aim(.open, 0)
            }
            return t < 2
        case .hop:
            if at(0) { hopDir = rand() < 0.5 ? -1 : 1 }
            for (q, x) in [(0.0, 46.0), (0.62, 0)] {
                let d = q > 0 ? -hopDir : hopDir
                if at(q) {
                    aim(.sy, 0.8)
                    aim(.lookX, d)
                }
                if at(q + 0.14) {
                    jump(400)
                    aim(.sy, 1.06)
                    aim(.px, hopDir * x)
                    aim(.lean, d * 0.14)
                }
                if at(q + 0.42) {
                    aim(.sy, 1)
                    aim(.lean, 0)
                }
            }
            return t < 1.6
        case .look:
            if at(0) {
                aim(.lookX, -1)
                aim(.lookY, -0.4)
                nudge(.earL, -0.1)
                nudge(.bendR, 0.05)
            }
            if at(0.9) {
                aim(.lookX, 1)
                aim(.lookY, -0.1)
                aim(.lean, 0.08)
            }
            if at(1.7) {
                aim(.lookX, 0.2)
                aim(.lean, 0)
            }
            return t < 2.1
        case .earFlick:
            if at(0) { ears[0].w[1] -= 26 }
            if at(0.16) { ears[0].w[2] += 24 }
            if at(0.5) {
                ears[1].w[2] += 22
                blink = 1
            }
            return t < 1.1
        case .groom:  // washes an ear with both paws
            if at(0) {
                aim(.lean, -0.2)
                aim(.earL, 1.95)
                aim(.bendL, 0.2)
                aim(.lookX, -1)
                aim(.lookY, 0.5)
            }
            if at(0.35) { aim(.lid, 1) }
            if t > 0.35, t < 2 {
                let k = sin((t - 0.35) * 13) * 15
                paws(-124, -92 + k, -92, -80 + k)
                aim(.lookY, 0.5 + k * 0.02)
            }
            if at(2) {
                rest()
                aim(.lean, 0.05)
            }
            return t < 2.4
        case .thump:
            for q in [0, 0.3, 0.6] {
                if at(q) { aim(.foot, 1) }
                if at(q + 0.13) {
                    aim(.foot, 0)
                    kick(.sy, -0.5)
                }
            }
            if at(0) {
                aim(.lookY, -0.2)
                aim(.squint, 0)
            }
            return t < 1.2
        case .boop:
            if at(0) {
                aim(.sy, 0.74)
                aim(.squint, 1)
                nudge(.earL, 0.35)
                nudge(.earR, 0.35)
            }
            if at(0.2) {
                aim(.sy, 1.1)
                jump(mood == .healthy ? 420 : 170)
            }
            if at(0.42) {
                rest()
                aim(.sy, 1)
                aim(.open, mood == .healthy ? 0.7 : 0)
            }
            if at(1) { rest() }
            return t < 1.3
        case .wave:
            if at(0) {
                aim(.lean, -0.12)
                aim(.open, 0.7)
            }
            if t < 1.5 { paws(-31, -24, 158 + sin(t * 16) * 13, -132) } else { paws() }
            if at(1.5) { rest() }
            return t < 1.9
        case .yawn:
            if at(0) {
                mouth = .yawn
                aim(.lid, 0.8)
                aim(.sy, 1.02)
            }
            if at(0.4) {
                aim(.open, 1.15)
                aim(.lid, 1)
                aim(.sy, 1.14)
                nudge(.earL, 0.5)
                nudge(.earR, 0.4)
                paws(-31, -24, 24, -74)
            }
            if at(1.6) {
                rest()
                aim(.sy, 0.88)
            }
            if at(1.8) { rest() }
            return t < 2.3
        case .nod:
            if t < 1.7 {
                aim(.lid, mix(0.55, 1, clamp(t / 1.2, 0, 1)))
                aim(.lean, 0.3 * clamp(t / 1.7, 0, 1))
                aim(.lookY, 1.3 * clamp(t / 1.7, 0, 1))
            }
            if at(1.75) {
                rest()
                kick(.sy, 4)
                aim(.lid, 0)
                ears[0].w[3] -= 15
                ears[1].w[3] += 15
            }
            if at(2.5) { aim(.lookX, -0.8) }
            if at(3) {
                aim(.lookX, 0)
                aim(.lid, 0.52)
            }
            return t < 3.4
        case .sneeze:
            if at(0) {
                aim(.lookY, -0.8)
                aim(.sy, 1.04)
                aim(.lid, 0.5)
            }
            if at(0.45) { aim(.sy, 1) }
            if at(0.7) {
                aim(.sy, 1.16)
                aim(.lookY, -1.5)
                aim(.open, 0.5)
                aim(.lid, 1)
                aim(.lean, -0.12)
            }
            if at(1.1) {
                aim(.sy, 0.62)
                aim(.squint, 1)
                aim(.open, 0.3)
                aim(.lookY, 1.6)
                aim(.lean, 0.18)
                let n = face(0, -92, 1.35)
                for i in 0..<7 {
                    let a = Double.pi * (0.12 + Double(i) * 0.127)
                    bits.append(
                        Bit(
                            kind: .line, at: Point(n.x + cos(a) * 60, n.y + 34 + sin(a) * 22),
                            v: Point(cos(a) * 420, sin(a) * 160), life: 0.36))
                }
            }
            if at(1.28) {
                rest()
                aim(.sy, 1.02)
                twitch = 2
            }
            if at(1.8) {
                rest()
                aim(.lid, 0.5)
            }
            return t < 2.4
        case .shiver:
            aim(.px, t < 1.1 ? sin(t * 62) * 5 : 0)
            aim(.squint, t < 1.1 ? 0.7 : 0)
            return t < 1.4
        case .peek:
            if at(0) {
                aim(.lid, 0.15)
                aim(.lookY, -0.6)
                aim(.sy, 0.95)
                nudge(.earL, -0.25)
            }
            if at(0.8) { aim(.lookX, 0.7) }
            if at(1.5) {
                rest()
                kick(.sy, -1.2)
            }
            return t < 2
        case .sigh:
            if at(0) { aim(.sy, 1.02) }
            if at(0.8) {
                aim(.sy, 0.78)
                aim(.open, 0.25)
            }
            if at(1.5) { rest() }
            return t < 2.2
        case .kick:  // out of the crouch, one foot flying
            if at(0) {
                aim(.lid, 0)
                aim(.melt, 0.05)
                aim(.sy, 1.35)
                aim(.lean, 0.45 * side)
                aim(.rot, -0.42 * side)
                aim(.open, 1)
                aim(.foot, 3.2)
                aim(.earL, 0.2)
                aim(.earR, 0.2)
                jump(520)
            }
            if at(0.5) {
                rest()
                aim(.lid, min(self[.lid], 0.2))
            }
            return t < 0.9
        case .stir:
            if at(0) {
                kick(.sy, 1.6)
                ears[0].w[2] -= 20
            }
            if at(0.3) { aim(.lookX, -0.7) }
            if at(1.1) { aim(.lookX, 0) }
            return t < 1.6
        case .dream:
            for q in [0, 0.22, 0.44] {
                if at(q) { aim(.foot, 0.5) } else if at(q + 0.11) { aim(.foot, 0) }
            }
            if at(0.3) { ears[1].w[3] += 16 }
            return t < 1.2
        }
    }
}
