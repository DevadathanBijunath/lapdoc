import AppKit
import BunnyMotion
import Diagnosis
import SwiftUI

/// Plays one whole check with example readings and saves each picture: `--film folder`.
/// It uses the same drawing and physics as the window. For the README, and for checking changes frame by frame.
@MainActor enum Film {
    static let size = CGSize(width: 900, height: 600), perSecond = 20.0, length = 18.5

    static func save(to folder: URL) -> Bool {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let d = Diagnoser.diagnose(Example.memory.readings), after = Diagnoser.diagnose(Example.memory.readings(without: ["example.browser"])), loads = Dictionary((d.pile + after.pile).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let bunny = Bunny(mood: .sleeping, rand: { 0.6 }), pile = Pile(), pencil = Pencil()
        guard let first = d.pile.first else { return false }
        var beats: [Double] = [], from = Point.zero, done = Set<String>()
        func once(_ name: String, _ when: Bool, _ f: () -> Void) { if when, done.insert(name).inserted { f() } }

        for frame in 0..<Int(length * perSecond) {
            let t = Double(frame) / perSecond
            once("wake", t >= 1.5) { bunny.setMood(.healthy, joy: false); bunny.play(.look) }
            if t >= 1.7, t < 5, frame % 4 == 0 { let i = Double(beats.count); beats.append(0.34 + 0.13 * sin(i * 1.9) + 0.09 * sin(i * 0.83)); bunny.gaze = Point(1, -0.5) }
            once("answer", t >= 5) { bunny.gaze = nil; bunny.setMood(.init(d.mood)); pile.drop(d.pile.map { ($0.id, $0.share, BunnyKeeper.half($0, of: d), $0.isBusy) }, after: 0.3) }
            once("grab", t >= 9.2) { from = pile.items.first { $0.id == first.id }?.at ?? .zero }
            if t >= 9.2, t < 10.2 { let k = min(1, (t - 9.2) / 0.8), e = k * k * (3 - 2 * k); pile.hold(first.id, at: from + (Point(330, -500) - from) * e) }
            once("let go", t >= 10.2) { _ = pile.release(first.id) }
            once("quit", t >= 11.6) { pile.remove(first.id); bunny.poke() }
            once("again", t >= 12.6) { for i in pile.items { pile.remove(i.id) }; beats = []; bunny.setMood(.healthy, joy: false) }
            if t >= 12.8, t < 14.4, frame % 4 == 0 { let i = Double(beats.count); beats.append(0.14 + 0.05 * sin(i * 1.7)); bunny.gaze = Point(1, -0.5) }
            once("better", t >= 14.4) { bunny.gaze = nil; bunny.play(.binky); pile.drop(after.pile.map { ($0.id, $0.share, BunnyKeeper.half($0, of: after), $0.isBusy) }, after: 1.9) }
            for _ in 0..<3 { bunny.step(1 / perSecond / 3); pile.step(1 / perSecond / 3, on: bunny) }

            let scene: Scenery = t < 1.5 ? .night : t < 5 || t >= 12.6 ? .day : .fever
            let part = Double(frame % 4) / 4
            let picture = ZStack(alignment: .topLeading) {
                SceneryView(scenery: scene)
                words(t, t < 14.4 ? d : after, beats, part, pencil).padding(.leading, 430).padding(.trailing, 40).frame(width: size.width, height: size.height - 30, alignment: .leading)
                Canvas { c, _ in
                    let stage = CGSize(width: 420, height: size.height), k = BunnyStage.scale(stage), f = BunnyStage.floor(stage)
                    var c = c
                    c.translateBy(x: f.x, y: f.y); c.scaleBy(x: k, y: k)
                    BunnyDrawing(b: bunny, pencil: pencil, c: c, loaded: !pile.isEmpty).draw()
                    PileDrawing(pile: pile, loads: loads, pencil: pencil, frame: bunny.wobbleFrame, c: c).draw()
                }
            }
            .frame(width: size.width, height: size.height).environment(\.colorScheme, .light)
            let r = ImageRenderer(content: picture); r.scale = 1
            guard let png = r.cgImage.flatMap({ NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }),
                  (try? png.write(to: folder.appendingPathComponent(String(format: "%03d.png", frame)))) != nil else { return false }
        }
        return true
    }

    @ViewBuilder private static func words(_ t: Double, _ d: Diagnosis, _ beats: [Double], _ part: Double, _ pencil: Pencil) -> some View {
        if t < 1.5 { Text("Why is my\nMac slow?").font(.system(size: 54, weight: .bold)).tracking(-1.4).foregroundStyle(.white) }
        else if t < 5 || (t >= 12.6 && t < 14.4) {
            VStack(alignment: .leading, spacing: 14) {
                Text(t < 5 ? "Looking around…" : "Checking again…").font(.system(size: 40, weight: .bold)).tracking(-0.8)
                Text("Processor").font(.system(size: 15, weight: .medium))
                Canvas { c, s in LiveView.graph(c, s, pencil, 200, beats, of: t < 5 ? 18 : 10, part: part, clock: t) }.frame(height: 80 + LiveView.over).padding(.top, -LiveView.over)
            }
            .foregroundStyle(Look.ink)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                Text("Example readings").font(.system(size: 13, weight: .medium)).foregroundStyle(Look.soft)
                Text(d.headline).lineLimit(2).font(.system(size: 46, weight: .bold)).tracking(-1.2)
                Text(t < 9 ? (d.lead?.evidence.first ?? "") : t < 10.2 ? "Drag an app off the bunny to quit it." : t < 11.6 ? "It always asks first." : t < 12.6 ? "Closed. Checking again…" : "I watched it and saw nothing slowing it down.")
                    .font(.system(size: 18)).foregroundStyle(Look.soft).lineSpacing(4).frame(height: 56, alignment: .top)
            }
            .foregroundStyle(Look.ink)
        }
    }
}
