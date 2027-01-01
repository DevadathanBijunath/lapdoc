import Foundation
@testable import BunnyMotion
@testable import Diagnosis

enum PileTests {
    static let all: [(String, () -> Void)] = [
        ("pilePicksWhatAPersonCanChange", pilePicksWhatAPersonCanChange),
        ("pileNeverGuessesWhenUnsure", pileNeverGuessesWhenUnsure),
        ("busyAppIsSizedByProcessor", busyAppIsSizedByProcessor),
        ("fullDiskJoinsThePile", fullDiskJoinsThePile),
        ("thingsLandAndStack", thingsLandAndStack), ("pileSurvivesEverything", pileSurvivesEverything),
        ("takingOneOffAsksFirst", takingOneOffAsksFirst),
        ("bunnyRisesWhenTheWeightGoes", bunnyRisesWhenTheWeightGoes),
        ("kickFliesToTheEdge", kickFliesToTheEdge), ("throwFreezesUntilAnswered", throwFreezesUntilAnswered),
        ("calmKickOnlyFades", calmKickOnlyFades), ("newReadingKeepsThePile", newReadingKeepsThePile),
        ("kicksSurviveAnything", kicksSurviveAnything),
        ("quietReallyRests", quietReallyRests), ("clicksOutsideGoThrough", clicksOutsideGoThrough),
        ("speedOfAThrow", speedOfAThrow), ("standsAboveTheDock", standsAboveTheDock),
    ]
    static let gib = 1_073_741_824.0
    static func mac(_ apps: [Measurements.AppUsage]) -> Measurements {
        Measurements(
            memory: .init(totalBytes: 8 * gib), cpu: .init(cores: 8, busy: 0.2), apps: apps,
            disk: .init(totalBytes: 500e9, freeBytes: 200e9),
            heat: .normal, lowPowerMode: false, uptimeDays: 1, startupHelpers: 1)
    }

    static func pilePicksWhatAPersonCanChange() {
        var apps = (1...8).map {
            Measurements.AppUsage(name: "App \($0)", bundleID: "a.\($0)", memoryBytes: Double($0) * 0.3 * gib)
        }
        apps.append(.init(name: "WindowServer", kind: .system, memoryBytes: 3 * gib))
        apps.append(.init(name: "helper", kind: .tool, memoryBytes: 2.8 * gib))
        let pile = Diagnoser.diagnose(mac(apps)).pile
        expect(pile.map(\.name) == ["helper", "App 8", "App 7", "App 6", "App 5"])
        expect(pile[0].kind == .program && pile[0].fix.action == .openActivityMonitor)
        expect(pile[1].fix.action == .quitApp(bundleID: "a.8", name: "App 8"))
        expect(pile[1].amount == "2.4 GB" && abs(pile[1].share - 0.3) < 0.001)
        expect(
            Diagnoser.diagnose(mac([.init(name: "Tiny", bundleID: "t", memoryBytes: 0.1 * gib)])).pile.isEmpty
        )
    }
    static func pileNeverGuessesWhenUnsure() {
        var m = mac([.init(name: "Big", bundleID: "b", memoryBytes: 4 * gib)])
        m.memory = nil
        expect(Diagnoser.diagnose(m).pile.isEmpty)
    }
    static func busyAppIsSizedByProcessor() {
        let p = Diagnoser.diagnose(
            mac([.init(name: "Export", bundleID: "e", coresUsed: 4, memoryBytes: 1 * gib)])
        ).pile
        expect(p.first?.isBusy == true && p.first?.amount == "50% of processor" && p.first?.share == 0.5)
    }
    static func fullDiskJoinsThePile() {
        var m = mac([])
        m.disk = .init(totalBytes: 245e9, freeBytes: 3e9)
        let p = Diagnoser.diagnose(m).pile
        expect(p.map(\.id) == ["disk"] && p[0].amount == "3 GB free" && p[0].fix.action == .openStorage)
    }

    static func scene(
        _ mood: Bunny.Mood = .sick, _ shares: [Double] = [0.4, 0.14, 0.08, 0.06, 0.05], busy: Bool = false
    ) -> (Bunny, Pile) {
        let b = Bunny(mood: mood, rand: { 0.6 })
        let p = Pile()
        p.drop(shares.enumerated().map { ("\($0)", $1, Pile.half($1), busy) }, after: 0.1)
        return (b, p)
    }
    static func run(_ b: Bunny, _ p: Pile, _ s: Double) {
        for _ in 0..<Int(s * 60) {
            b.step(1.0 / 60)
            p.step(1.0 / 60, on: b)
        }
    }

    static func thingsLandAndStack() {
        let (b, p) = scene()
        b.nextIdle = 99
        run(b, p, 6)
        expect(p.items.allSatisfy { $0.phase == .stacked && $0.landed })
        for (lower, upper) in zip(p.items, p.items.dropFirst()) {
            let gap = (lower.at.y - lower.half) - (upper.at.y + upper.half)
            expect(abs(gap) < 8)  // touching, not floating or sunk in
            expect(abs(lower.at.x - upper.at.x) < lower.half)  // balanced
        }
        if p.speed >= 14 { print("    still moving: \(p.items.map { ($0.v, $0.spin) })") }
        expect(p.speed < 14)  // at rest, apart from breathing
        expect(p.weight == 1)
    }
    static func pileSurvivesEverything() {
        for m in Bunny.Mood.allCases {
            let (b, p) = scene(m, busy: true)
            for i in 0..<3600 {
                b.step(1.0 / 60)
                p.step(i % 97 == 0 ? 0.05 : 1.0 / 60, on: b)
                if i % 400 == 200 { b.pull(Point(190, -190)) }
                if i % 400 == 240 { b.letGo() }
                if i % 300 == 100 { b.poke() }
                guard
                    p.items.allSatisfy({
                        $0.at.x.isFinite && $0.at.y.isFinite && abs($0.at.x) < 480 && $0.at.y > -1600
                            && $0.at.y < 0 && abs($0.angle) < 2
                    })
                else {
                    print("    \(m) at step \(i): \(p.items.map { (Int($0.at.x), Int($0.at.y), $0.angle) })")
                    expect(false)
                    break
                }
            }
        }
    }
    static func takingOneOffAsksFirst() {
        let (b, p) = scene()
        run(b, p, 5)
        expect(p.hit(p.items[1].at) == "1")
        p.hold("1", at: Point(20, -300))
        run(b, p, 0.3)
        expect(!p.release("1") && p.items.last?.id == "1")  // barely moved: back it goes, on top
        p.hold("1", at: Point(260, -300))
        run(b, p, 0.5)
        expect(p.release("1"))
        run(b, p, 3)
        expect(p.items.contains { $0.id == "1" && $0.phase == .aside })  // waits for the answer
        p.putBack("1")
        run(b, p, 3)
        expect(p.items.count == 5 && p.items.allSatisfy(\.landed))
        p.remove("1")
        run(b, p, 1)
        expect(p.items.count == 4)
    }
    static func kickFliesToTheEdge() {
        for side in [1.0, -1] {
            for id in ["0", "2", "4"] {
                let (b, p) = scene()
                p.room = .init(left: -500, right: 1300, top: -900)
                run(b, p, 5)
                let from = p.items.first { $0.id == id }!.at
                p.kick(id, side: side)
                b.kick(side: side)
                expect(
                    p.pace == Pile.slowPace && p.shake > 0 && p.items.first { $0.id == id }?.phase == .flying)
                p.remove(id)  // the late "it closed" must not stop the flight
                run(b, p, 0.2)
                let slow = p.items.first { $0.id == id }!
                expect((slow.at.x - from.x) * side > 60 && p.cracks.isEmpty)  // on its way, slowly
                run(b, p, 0.15)
                expect(p.pace == 1)
                var t = 0.0
                while p.cracks.isEmpty, t < 2 {
                    run(b, p, 1.0 / 30)
                    t += 1.0 / 30
                }
                expect(p.cracks.first?.at.x == (side > 0 ? 1300 : -500) && p.cracks[0].rays.count == 11)
                run(b, p, 4)
                expect(p.cracks.isEmpty && p.shake == 0 && !p.isInTheAir)  // the crack has faded
                // The rest dropped back.
                expect(p.items.count == 4 && p.items.allSatisfy { $0.phase == .stacked && $0.landed })
            }
        }
    }
    static func throwFreezesUntilAnswered() {
        let (b, p) = scene()
        run(b, p, 5)
        func take(_ at: Point, _ speed: Point) -> Bool {
            p.hold("1", at: at)
            run(b, p, 0.4)
            return p.release("1", speed: speed)
        }
        expect(!take(Point(30, -400), Point(300, 100)))
        run(b, p, 3)  // slow and close: just put down
        expect(take(Point(30, -500), Point(-1500, -600)))  // fast: a throw, even from close by
        let at = p.items.last { $0.id == "1" }!.at
        run(b, p, 60)
        // A minute later it still hangs there.
        expect(p.items.first { $0.id == "1" }?.at == at && p.items.count == 5 && p.cracks.isEmpty)
        p.putBack("1")
        run(b, p, 4)
        expect(p.items.last?.id == "1" && p.items.allSatisfy(\.landed) && !p.isInTheAir)
        expect(take(Point(30, -500), Point(-1500, -600)))
        p.sendOff("1")
        run(b, p, 0.6)
        expect(p.cracks.first?.at.x == p.room.left)  // goes the way it was thrown
        run(b, p, 3)
        expect(p.items.count == 4)
        p.hold("2", at: Point(5000, -5000))
        run(b, p, 1)
        expect(p.release("2"))
        let two = p.items.first { $0.id == "2" }!
        // Stays where it can be seen.
        expect(two.at.x + two.half <= p.room.right && two.at.y - two.half >= p.room.top)
    }
    static func calmKickOnlyFades() {
        let (b, p) = scene()
        b.calm = true
        p.calm = true
        run(b, p, 5)
        let others = p.items.dropFirst().map(\.at)
        let at = p.items[0].at
        p.kick("0", side: 1)
        b.kick(side: 1)
        expect(p.pace == 1 && p.shake == 0)
        run(b, p, 0.3)
        expect(p.items[0].at == at && p.items[0].alpha < 1 && p.cracks.isEmpty && others.count == 4)
        run(b, p, 0.5)
        expect(p.items.count == 4 && p.cracks.isEmpty)
        p.hold("1", at: Point(300, -300))
        run(b, p, 0.5)
        expect(p.release("1"))
        p.sendOff("1")
        run(b, p, 1)
        expect(p.items.count == 3 && p.cracks.isEmpty && p.shake == 0)
    }
    static func newReadingKeepsThePile() {
        let (b, p) = scene(.sick, [0.4, 0.14, 0.08])
        run(b, p, 5)
        p.update([("0", 0.1, 36, false), ("2", 0.08, 32, true), ("new", 0.2, 50, false)])
        run(b, p, 6)
        expect(p.items.map(\.id) == ["0", "2", "new"] && abs(p.items[0].half - 36) < 1 && p.items[1].isBusy)
        expect(p.items.allSatisfy { $0.phase == .stacked && $0.landed })
        p.hold("0", at: Point(300, -400))
        run(b, p, 0.5)
        expect(p.release("0"))
        p.update([])
        run(b, p, 2)
        // Never takes away what was just asked about.
        expect(p.items.map(\.id) == ["0"] && p.items[0].phase == .aside)
    }
    /// The desktop bunny stops drawing once this is true, so it must become true, and stay so.
    static func quietReallyRests() {
        for m in [Bunny.Mood.healthy, .tired, .sick, .verySick] {
            let (b, p) = scene(m, busy: true)
            run(b, p, 6)
            b.isQuiet = true
            run(b, p, 7)
            for _ in 0..<1200 {
                b.step(1.0 / 60)
                p.step(1.0 / 60, on: b)
                if b.picturesPerSecond > 10 || p.speed > 32 {
                    print("    \(m): \(b.action as Any) \(p.speed)")
                    expect(false)
                    break
                }
            }
            b.fidget()
            b.step(1.0 / 60)
            b.step(1.0 / 60)
            expect(b.action != nil)
        }
    }
    /// A click counts on the body and on each app, and nowhere beside them.
    static func clicksOutsideGoThrough() {
        for m in Bunny.Mood.allCases {
            let (b, p) = scene(m)
            run(b, p, 7)
            let boxes = b.touchable
            expect(!boxes.isEmpty && p.touchable.count == p.items.count)
            let middle = b.place(0, -60)
            expect(boxes.contains { $0.contains(CGPoint(x: middle.x, y: middle.y)) })
            for r in boxes {
                expect(r.maxY <= 1 && r.minX > b.place(-160, -78).x - 1 && r.maxX < b.place(160, -78).x + 1)
            }
            for i in p.items {
                expect(
                    p.touchable.contains {
                        $0.id == i.id && abs($0.box.midX - i.at.x) < 0.01 && $0.box.width <= i.half * 2.01
                    })
            }
            if let one = p.items.first {
                p.hold(one.id, at: Point(0, -700))
                expect(!p.touchable.contains { $0.id == one.id })
            }
        }
        let b = Bunny(mood: .healthy)
        b.pull(Point(190, -60))
        for _ in 0..<60 { b.step(1.0 / 60) }
        expect(b.touchable.allSatisfy { $0.width > 0 && $0.height > 0 && $0.width < 330 })
    }
    static func speedOfAThrow() {
        var t = Toss()
        expect(t.speed(at: 1) == .zero)
        for i in 0..<20 { t.add(Point(Double(i) * 10, 0), at: Double(i) / 100) }
        expect(abs(t.speed(at: 0.2).x - 1000) < 1)
        expect(t.speed(at: 0.5) == .zero)  // held still first: put down, not thrown
    }
    static func standsAboveTheDock() {
        let a = Perch.Screen(
            id: 1, frame: CGRect(x: 0, y: 0, width: 1200, height: 750),
            free: CGRect(x: 0, y: 70, width: 1200, height: 650))
        let b = Perch.Screen(
            id: 2, frame: CGRect(x: 1200, y: -200, width: 1900, height: 1000),
            free: CGRect(x: 1200, y: -200, width: 1900, height: 1000))
        let one = Perch.stand(on: 1, along: 1, screens: [a, b])!
        expect(one.foot == CGPoint(x: 1200 - Perch.half, y: 70))
        expect(Perch.stand(on: 2, along: 0, screens: [a, b])!.foot == CGPoint(x: 1200 + Perch.half, y: -200))
        expect(Perch.stand(on: 2, along: 0.5, screens: [a])!.screen.id == 1)  // its screen was unplugged
        expect(Perch.stand(on: 1, along: 0.5, screens: []) == nil)
        for x in [0.0, 0.3, 1] {
            expect(abs(Perch.along(Perch.stand(on: 1, along: x, screens: [a])!.foot.x, on: a) - x) < 1e-9)
        }
        let tiny = Perch.Screen(
            id: 3, frame: CGRect(x: 0, y: 0, width: 100, height: 100),
            free: CGRect(x: 0, y: 0, width: 100, height: 100))
        expect(
            Perch.stand(on: 3, along: .nan, screens: [tiny])!.foot.x == 50 && Perch.along(20, on: tiny) == 0.5
        )
    }
    static func kicksSurviveAnything() {
        for m in Bunny.Mood.allCases {
            let (b, p) = scene(m, busy: true)
            var n = 0
            for i in 0..<5400 {
                b.step(1.0 / 60)
                p.step(i % 97 == 0 ? 0.05 : 1.0 / 60, on: b)
                if i % 240 == 100 { b.brace(side: i % 480 < 240 ? 1 : -1) }
                if i % 240 == 160, let id = p.items.last(where: { $0.phase == .stacked })?.id {
                    p.kick(id, side: i % 480 < 240 ? 1 : -1)
                    b.kick(side: 1)
                    n += 1
                }
                if i % 240 == 200 {
                    p.update([("\(n)", 0.3, 60, false), ("x\(n)", 0.1, 40, true), ("y", 0.1, 40, true)])
                }
                guard p.items.count < 12,
                    p.items.allSatisfy({
                        $0.at.x.isFinite && $0.at.y.isFinite && abs($0.at.x) < 4000 && $0.at.y < 60
                    })
                else {
                    print("    \(m) at \(i): \(p.items.map(\.at))")
                    expect(false)
                    break
                }
            }
            expect(n > 10)
        }
    }
    static func bunnyRisesWhenTheWeightGoes() {
        let (b, p) = scene()
        b.nextIdle = 999
        run(b, p, 6)
        let low = b.place(0, -250).y
        for i in p.items { p.remove(i.id) }
        run(b, p, 4)
        expect(b.place(0, -250).y < low - 25)
    }
}
