import AppKit
import BunnyMotion
import Diagnosis
import SwiftUI

/// Plays one whole check with example readings and saves each picture: `--film folder`.
/// It uses the same drawing and physics as the window. For the README, and for checking changes frame by
/// frame.
@MainActor final class Film {
    private static let size = CGSize(width: 900, height: 600)
    private static let perSecond = 20.0
    private static let length = 18.5

    // When each part of the story begins, in seconds.
    private static let wakes = 1.5
    private static let answers = 5.0
    private static let grabs = 9.2
    private static let letsGo = 10.2
    private static let closes = 11.6
    private static let checksAgain = 12.6
    private static let isBetter = 14.4

    static func save(to folder: URL) -> Bool {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let film = Film()
        for number in 0..<Int(length * perSecond) {
            let time = Double(number) / perSecond
            film.play(time, number)
            let renderer = ImageRenderer(content: film.picture(time, number))
            renderer.scale = 1
            let file = folder.appendingPathComponent(String(format: "%03d.png", number))
            guard let png = renderer.cgImage?.png, (try? png.write(to: file)) != nil else { return false }
        }
        return true
    }

    private let before = Diagnoser.diagnose(Example.memory.readings)
    private let after = Diagnoser.diagnose(Example.memory.readings(without: ["example.browser"]))
    private let bunny = Bunny(mood: .sleeping, rand: { 0.6 })
    private let pile = Pile()
    private let pencil = Pencil()
    private var beats: [Double] = []
    private var grabbedAt = Point.zero
    private var done = Set<String>()

    private func once(_ name: String, _ isTime: Bool, _ what: () -> Void) {
        if isTime, done.insert(name).inserted { what() }
    }
    private func drop(_ d: Diagnosis, after delay: Double) {
        pile.drop(d.pile.map { ($0.id, $0.share, BunnyKeeper.half($0, of: d), $0.isBusy) }, after: delay)
    }

    /// Everything that happens up to this picture.
    private func play(_ t: Double, _ number: Int) {
        let biggest = before.pile[0].id
        once("wake", t >= Self.wakes) {
            bunny.setMood(.healthy, joy: false)
            bunny.play(.look)
        }
        if t >= 1.7, t < Self.answers, number % 4 == 0 {
            let i = Double(beats.count)
            beats.append(0.34 + 0.13 * sin(i * 1.9) + 0.09 * sin(i * 0.83))
            bunny.gaze = Point(1, -0.5)
        }
        once("answer", t >= Self.answers) {
            bunny.gaze = nil
            bunny.setMood(.init(before.mood))
            drop(before, after: 0.3)
        }
        once("grab", t >= Self.grabs) {
            grabbedAt = pile.items.first { $0.id == biggest }?.at ?? .zero
        }
        if t >= Self.grabs, t < Self.letsGo {
            let part = min(1, (t - Self.grabs) / 0.8)
            let eased = part * part * (3 - 2 * part)
            pile.hold(biggest, at: grabbedAt + (Point(330, -500) - grabbedAt) * eased)
        }
        once("let go", t >= Self.letsGo) { _ = pile.release(biggest) }
        once("quit", t >= Self.closes) {
            pile.remove(biggest)
            bunny.poke()
        }
        once("again", t >= Self.checksAgain) {
            for item in pile.items { pile.remove(item.id) }
            beats = []
            bunny.setMood(.healthy, joy: false)
        }
        if t >= 12.8, t < Self.isBetter, number % 4 == 0 {
            let i = Double(beats.count)
            beats.append(0.14 + 0.05 * sin(i * 1.7))
            bunny.gaze = Point(1, -0.5)
        }
        once("better", t >= Self.isBetter) {
            bunny.gaze = nil
            bunny.play(.binky)
            drop(after, after: 1.9)
        }
        for _ in 0..<3 {
            bunny.step(1 / Self.perSecond / 3)
            pile.step(1 / Self.perSecond / 3, on: bunny)
        }
    }

    private func picture(_ t: Double, _ number: Int) -> some View {
        let isDay = t < Self.answers || t >= Self.checksAgain
        let scene: Scenery = t < Self.wakes ? .night : isDay ? .day : .fever
        let size = Self.size
        return ZStack(alignment: .topLeading) {
            SceneryView(scenery: scene)
            words(t, part: Double(number % 4) / 4)
                .padding(.leading, 430)
                .padding(.trailing, 40)
                .frame(width: size.width, height: size.height - 30, alignment: .leading)
            Canvas { c, _ in self.drawBunny(c) }
        }
        .frame(width: size.width, height: size.height).environment(\.colorScheme, .light)
    }

    private func drawBunny(_ c: GraphicsContext) {
        let stage = CGSize(width: 420, height: Self.size.height)
        let floor = BunnyStage.floor(stage)
        let k = BunnyStage.scale(stage)
        let loads = Dictionary(
            (before.pile + after.pile).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var c = c
        c.translateBy(x: floor.x, y: floor.y)
        c.scaleBy(x: k, y: k)
        BunnyDrawing(b: bunny, pencil: pencil, c: c, loaded: !pile.isEmpty).draw()
        PileDrawing(pile: pile, loads: loads, pencil: pencil, frame: bunny.wobbleFrame, c: c).draw()
    }

    @ViewBuilder private func words(_ t: Double, part: Double) -> some View {
        if t < Self.wakes {
            Text("Why is my\nMac slow?")
                .font(.system(size: 54, weight: .bold))
                .tracking(-1.4)
                .foregroundStyle(.white)
        } else if t < Self.answers || (t >= Self.checksAgain && t < Self.isBetter) {
            let isFirst = t < Self.answers
            VStack(alignment: .leading, spacing: 14) {
                Text(isFirst ? "Looking around…" : "Checking again…")
                    .font(.system(size: 40, weight: .bold))
                    .tracking(-0.8)
                Text("Processor").font(.system(size: 15, weight: .medium))
                Canvas { [pencil, beats] c, s in
                    LiveView.graph(c, s, pencil, 200, beats, of: isFirst ? 18 : 10, part: part, clock: t)
                }
                .frame(height: 80 + LiveView.over)
                .padding(.top, -LiveView.over)
            }
            .foregroundStyle(Look.ink)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                Text("Example readings")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Look.soft)
                Text((t < Self.isBetter ? before : after).headline)
                    .lineLimit(2)
                    .font(.system(size: 46, weight: .bold))
                    .tracking(-1.2)
                Text(line(t))
                    .font(.system(size: 18))
                    .foregroundStyle(Look.soft)
                    .lineSpacing(4)
                    .frame(height: 56, alignment: .top)
            }
            .foregroundStyle(Look.ink)
        }
    }

    private func line(_ t: Double) -> String {
        if t < 9 { return before.lead?.evidence.first ?? "" }
        if t < Self.letsGo { return "Drag an app off the bunny to quit it." }
        if t < Self.closes { return "It always asks first." }
        if t < Self.checksAgain { return "Closed. Checking again…" }
        return "I watched it and saw nothing slowing it down."
    }
}
