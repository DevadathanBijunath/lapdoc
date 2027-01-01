import Foundation
@testable import BunnyMotion

/// `golden.json` holds exact poses from the original `bunny.js`.
private struct Golden: Decodable {
    struct Pose: Decodable {
        var action: String?, mood: String, t: Double, py: Double, springs: [String: Double], earL: [Double],
            earR: [Double], top: [Double]
    }
    var poses: [Pose]
}

enum BunnyTests {
    static let all: [(String, () -> Void)] = [
        ("matchesTheOriginalBunny", matchesTheOriginalBunny),
        ("staysSaneForAMinuteInEveryMood", staysSaneForAMinuteInEveryMood),
        ("everyMovementFinishes", everyMovementFinishes), ("calmModeStaysPut", calmModeStaysPut),
        ("gettingBetterJumps", gettingBetterJumps),
        ("crouchWaitsForTheKick", crouchWaitsForTheKick),
    ]

    static func matchesTheOriginalBunny() {
        let file = URL(fileURLWithPath: "Tests/DiagnosisTests/golden.json")
        guard let data = try? Data(contentsOf: file),
            let golden = try? JSONDecoder().decode(Golden.self, from: data)
        else {
            expect(false)
            return
        }
        expect(golden.poses.count == 68)
        var worst = (0.0, "")
        var b = Bunny()
        var key = ""
        for p in golden.poses {
            let name = "\(p.action ?? "rest") \(p.mood)"
            if name != key {
                key = name
                b = Bunny(mood: Bunny.Mood(rawValue: p.mood)!, rand: { 0.6 })
                b.nextIdle = 99
                b.blinkAt = 99
                if p.action == "pull" {
                    b.pull(Point(90, -130))
                } else if let a = p.action {
                    b.play(Move(rawValue: a)!)
                }
            }
            for i in (Int((p.t * 60).rounded()) - 14)...Int((p.t * 60).rounded()) {
                b.step(1.0 / 60)
                if p.action == "pull", i == 30 { b.letGo() }
            }
            func check(_ mine: Double, _ theirs: Double, _ what: String) {
                let off = abs(mine - theirs)
                if off > worst.0 { worst = (off, "\(name) at \(p.t): \(what)") }
                if off > 0.0002 {
                    print("    \(name) at \(p.t): \(what) is \(mine), should be \(theirs)")
                    expect(false)
                }
            }
            check(b.py, p.py, "height")
            expect(p.springs.count == Bunny.Part.allCases.count)
            for part in Bunny.Part.allCases { check(b[part], p.springs["\(part)"] ?? .nan, "\(part)") }
            for i in 0..<6 {
                check(b.ears[0].a[i], p.earL[i], "left ear \(i)")
                check(b.ears[1].a[i], p.earR[i], "right ear \(i)")
            }
            let top = b.place(0, -250)
            check(top.x, p.top[0], "top x")
            check(top.y, p.top[1], "top y")
        }
        print("      furthest from the original: \(worst.0) (\(worst.1))")
    }

    static func staysSaneForAMinuteInEveryMood() {
        for m in Bunny.Mood.allCases {
            let b = Bunny(mood: m)
            for i in 0..<3600 {
                b.step(1.0 / 60)
                if i % 500 == 9 { b.pull(Point(190, -190)) }
                if i % 500 == 40 { b.letGo() }
                if i % 700 == 300 { b.poke() }
                guard b.ears.allSatisfy({ $0.a.allSatisfy(\.isFinite) }),
                    b.value.allSatisfy({ $0.isFinite && abs($0) <= 400 }), b.py <= 0
                else {
                    expect(false)
                    break
                }
            }
        }
    }

    static func everyMovementFinishes() {
        expect(Move.allCases.count == 17)
        for m in Move.allCases {
            let b = Bunny()
            b.play(m)
            var t = 0.0
            while b.action == m, t < 6 {
                b.step(1.0 / 60)
                t += 1.0 / 60
            }
            expect(t < 6)
        }
    }

    static func calmModeStaysPut() {
        for m in Bunny.Mood.allCases {
            let b = Bunny(mood: m, calm: true)
            for _ in 0..<1200 {
                b.step(1.0 / 60)
                if b.action != nil || b.wobbleFrame != 0 {
                    expect(false)
                    break
                }
            }
        }
        let b = Bunny(mood: .sick, calm: true)
        b.setMood(.healthy)
        expect(b.action == nil)
    }

    static func crouchWaitsForTheKick() {
        for m in [Bunny.Mood.healthy, .tired, .sick, .verySick] {
            for side in [1.0, -1] {
                let b = Bunny(mood: m, rand: { 0.6 })
                b.brace(side: side)
                for _ in 0..<1200 { b.step(1.0 / 60) }  // 20 seconds, longer than any app gets
                expect(b.isBraced && b.action == nil && b.py == 0 && b[.sy] < 0.65)
                b.kick(side: side)
                var foot = 0.0
                var high = 0.0
                for _ in 0..<30 {
                    b.step(1.0 / 60)
                    foot = max(foot, b[.foot])
                    high = min(high, b.py)
                }
                expect(!b.isBraced && foot > 2 && high < -30 && b[.lean] * side > 0)
                for _ in 0..<60 { b.step(1.0 / 60) }
                expect(b.action != .kick)
            }
        }
        let b = Bunny(mood: .sick, rand: { 0.6 })
        b.brace(side: 1)
        b.relax()
        for _ in 0..<60 { b.step(1.0 / 60) }
        expect(!b.isBraced && abs(b[.sy] - 0.94) < 0.05)  // no kick, it just stands up again
    }

    static func gettingBetterJumps() {
        let b = Bunny(mood: .sick)
        b.setMood(.healthy)
        expect(b.action == .binky)
        var highest = 0.0
        for _ in 0..<60 {
            b.step(1.0 / 60)
            highest = min(highest, b.py)
        }
        expect(highest < -100)
        let quiet = Bunny(mood: .sleeping)
        quiet.setMood(.healthy, joy: false)
        expect(quiet.action == nil)
    }
}
