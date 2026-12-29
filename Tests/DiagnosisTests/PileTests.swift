import Foundation
@testable import BunnyMotion
@testable import Diagnosis

enum PileTests {
    static let all: [(String, () -> Void)] = [
        ("pilePicksWhatAPersonCanChange", pilePicksWhatAPersonCanChange), ("pileNeverGuessesWhenUnsure", pileNeverGuessesWhenUnsure),
        ("busyAppIsSizedByProcessor", busyAppIsSizedByProcessor), ("fullDiskJoinsThePile", fullDiskJoinsThePile),
        ("thingsLandAndStack", thingsLandAndStack), ("pileSurvivesEverything", pileSurvivesEverything),
        ("takingOneOffAsksFirst", takingOneOffAsksFirst), ("bunnyRisesWhenTheWeightGoes", bunnyRisesWhenTheWeightGoes),
    ]
    static let gib = 1_073_741_824.0
    static func mac(_ apps: [Measurements.AppUsage]) -> Measurements {
        Measurements(memory: .init(totalBytes: 8 * gib), cpu: .init(cores: 8, busy: 0.2), apps: apps, disk: .init(totalBytes: 500e9, freeBytes: 200e9),
                     heat: .normal, lowPowerMode: false, uptimeDays: 1, startupHelpers: 1)
    }

    static func pilePicksWhatAPersonCanChange() {
        var apps = (1...8).map { Measurements.AppUsage(name: "App \($0)", bundleID: "a.\($0)", memoryBytes: Double($0) * 0.3 * gib) }
        apps.append(.init(name: "WindowServer", kind: .system, memoryBytes: 3 * gib))
        apps.append(.init(name: "helper", kind: .tool, memoryBytes: 2.8 * gib))
        let pile = Diagnoser.diagnose(mac(apps)).pile
        expect(pile.map(\.name) == ["helper", "App 8", "App 7", "App 6", "App 5"])
        expect(pile[0].kind == .program && pile[0].fix.action == .openActivityMonitor)
        expect(pile[1].fix.action == .quitApp(bundleID: "a.8", name: "App 8"))
        expect(pile[1].amount == "2.4 GB" && abs(pile[1].share - 0.3) < 0.001)
        expect(Diagnoser.diagnose(mac([.init(name: "Tiny", bundleID: "t", memoryBytes: 0.1 * gib)])).pile.isEmpty)
    }
    static func pileNeverGuessesWhenUnsure() {
        var m = mac([.init(name: "Big", bundleID: "b", memoryBytes: 4 * gib)]); m.memory = nil
        expect(Diagnoser.diagnose(m).pile.isEmpty)
    }
    static func busyAppIsSizedByProcessor() {
        let p = Diagnoser.diagnose(mac([.init(name: "Export", bundleID: "e", coresUsed: 4, memoryBytes: 1 * gib)])).pile
        expect(p.first?.isBusy == true && p.first?.amount == "50% of processor" && p.first?.share == 0.5)
    }
    static func fullDiskJoinsThePile() {
        var m = mac([]); m.disk = .init(totalBytes: 245e9, freeBytes: 3e9)
        let p = Diagnoser.diagnose(m).pile
        expect(p.map(\.id) == ["disk"] && p[0].amount == "3 GB free" && p[0].fix.action == .openStorage)
    }

    static func scene(_ mood: Bunny.Mood = .sick, _ shares: [Double] = [0.4, 0.14, 0.08, 0.06, 0.05], busy: Bool = false) -> (Bunny, Pile) {
        let b = Bunny(mood: mood, rand: { 0.6 }), p = Pile()
        p.drop(shares.enumerated().map { ("\($0)", $1, Pile.half($1), busy) }, after: 0.1)
        return (b, p)
    }
    static func run(_ b: Bunny, _ p: Pile, _ s: Double) { for _ in 0..<Int(s * 60) { b.step(1.0 / 60); p.step(1.0 / 60, on: b) } }

    static func thingsLandAndStack() {
        let (b, p) = scene(); b.nextIdle = 99
        run(b, p, 6)
        expect(p.items.allSatisfy { $0.phase == .stacked && $0.landed })
        for (lower, upper) in zip(p.items, p.items.dropFirst()) {
            let gap = (lower.at.y - lower.half) - (upper.at.y + upper.half)
            expect(abs(gap) < 8)                                        // touching, not floating or sunk in
            expect(abs(lower.at.x - upper.at.x) < lower.half)            // balanced
        }
        if p.speed >= 14 { print("    still moving: \(p.items.map { ($0.v, $0.spin) })") }
        expect(p.speed < 14)                                            // at rest, apart from breathing
        expect(p.weight == 1)
    }
    static func pileSurvivesEverything() {
        for m in Bunny.Mood.allCases {
            let (b, p) = scene(m, busy: true)
            for i in 0..<3600 {
                b.step(1.0 / 60); p.step(i % 97 == 0 ? 0.05 : 1.0 / 60, on: b)
                if i % 400 == 200 { b.pull(Point(190, -190)) }
                if i % 400 == 240 { b.letGo() }
                if i % 300 == 100 { b.poke() }
                guard p.items.allSatisfy({ $0.at.x.isFinite && $0.at.y.isFinite && abs($0.at.x) < 480 && $0.at.y > -1600 && $0.at.y < 0 && abs($0.angle) < 2 }) else {
                    print("    \(m) at step \(i): \(p.items.map { (Int($0.at.x), Int($0.at.y), $0.angle) })"); expect(false); break
                }
            }
        }
    }
    static func takingOneOffAsksFirst() {
        let (b, p) = scene(); run(b, p, 5)
        expect(p.hit(p.items[1].at) == "1")
        p.hold("1", at: Point(20, -300)); run(b, p, 0.3)
        expect(!p.release("1") && p.items.last?.id == "1")              // barely moved: back it goes, on top
        p.hold("1", at: Point(260, -300)); run(b, p, 0.5)
        expect(p.release("1"))
        run(b, p, 3)
        expect(p.items.contains { $0.id == "1" && $0.phase == .aside })   // waits for the answer
        p.putBack("1"); run(b, p, 3)
        expect(p.items.count == 5 && p.items.allSatisfy(\.landed))
        p.remove("1"); run(b, p, 1)
        expect(p.items.count == 4)
    }
    static func bunnyRisesWhenTheWeightGoes() {
        let (b, p) = scene(); b.nextIdle = 999; run(b, p, 6)
        let low = b.place(0, -250).y
        for i in p.items { p.remove(i.id) }
        run(b, p, 4)
        expect(b.place(0, -250).y < low - 25)
    }
}
