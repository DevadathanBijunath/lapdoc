import AppKit
import BunnyMotion
import Diagnosis
import SwiftUI

/// The left side of the window: draws the bunny and its pile, and turns the mouse into pulls, pokes and
/// throws.
struct BunnyStage: View {
    @ObservedObject var keeper: BunnyKeeper
    /// Points per drawing unit, and where the floor is.
    static func scale(_ s: CGSize) -> CGFloat { min(s.width / 520, s.height / 815) }
    static func floor(_ s: CGSize) -> CGPoint { CGPoint(x: s.width * 0.44, y: s.height * 0.885) }
    static func units(_ p: CGPoint, in s: CGSize) -> Point {
        let k = scale(s)
        let f = floor(s)
        return Point((p.x - f.x) / k, (p.y - f.y) / k)
    }
    @GestureState private var touching = false
    /// True when the mouse went down on the bunny, false when beside it.
    @State private var grabbed: Bool?
    @State private var pulling = false
    /// The thing in the hand, and where it is held.
    @State private var taken: (load: Load, grip: Point)?
    @State private var toss = Toss()
    @State private var moved = false
    /// While a question is open, the bunny and the pile wait for the answer.
    var isAsking = false
    /// How wide the whole window is, for dragging things out.
    var room: CGFloat = 0

    private static let start = Date()
    private var described: String {
        let mood = keeper.bunny.mood == .verySick ? "very sick" : keeper.bunny.mood.rawValue
        let on = keeper.pile.items.compactMap { keeper.loads[$0.id] }.map { "\($0.name), \($0.amount)" }
        return on.isEmpty ? mood : mood + ". On its head: " + on.joined(separator: "; ")
    }

    private func picture(_ now: Date, _ size: CGSize) -> some View {
        Canvas { context, _ in
            keeper.advance(to: now)
            let k = Self.scale(size)
            let f = Self.floor(size)
            keeper.pile.room = .init(left: -f.x / k, right: (max(room, size.width) - f.x) / k, top: -f.y / k)
            let jolt = PileDrawing.jolt(keeper.pile, keeper.bunny.t)
            context.translateBy(x: f.x + jolt.x, y: f.y + jolt.y)
            context.scaleBy(x: k, y: k)
            BunnyDrawing(b: keeper.bunny, pencil: keeper.pencil, c: context, loaded: !keeper.pile.isEmpty)
                .draw()
            let things = PileDrawing(
                pile: keeper.pile, loads: keeper.loads, pencil: keeper.pencil,
                frame: keeper.bunny.wobbleFrame, c: context, wholeNames: true)
            things.draw()
            things.cracks(px: 1 / k)
        }
    }

    // MARK: - The mouse

    /// Called when the button goes down, and for every move until it comes up.
    private func touch(from start: CGPoint, to end: CGPoint, in size: CGSize) {
        guard !isAsking else { return }
        let from = Self.units(start, in: size)
        let to = Self.units(end, in: size)
        if grabbed == nil, taken == nil {
            if let l = keeper.thing(at: from), let item = keeper.item(l.id) {
                taken = (l, item.at - from)
            } else {
                grabbed = abs(from.x) < 200 && from.y > -400 && from.y < 30
            }
        }
        if let taken {
            toss.add(to, at: ProcessInfo.processInfo.systemUptime)
            if abs(end.x - start.x) + abs(end.y - start.y) > 4 { moved = true }
            if moved { keeper.drag(taken.load, to: to + taken.grip) }
        } else if grabbed == true {
            let k = Self.scale(size)
            let d = Point((end.x - start.x) / k, (end.y - start.y) / k)
            if abs(d.x) + abs(d.y) > 8 { pulling = true }
            if pulling { keeper.pull(d) }
        }
    }

    /// The button came up. A click on an app asks about it, and a click on the bunny is a poke.
    private func finish() {
        if let taken {
            if moved {
                keeper.drop(taken.load, speed: toss.speed(at: ProcessInfo.processInfo.systemUptime))
            } else {
                keeper.ask(taken.load)
            }
        } else if pulling {
            keeper.letGo()
        } else if grabbed == true {
            keeper.poke()
        }
        grabbed = nil
        pulling = false
        taken = nil
        moved = false
        toss = Toss()
    }

    var body: some View {
        GeometryReader { g in
            ZStack {  // not a Group: switching timers inside one would cancel a drag
                // A plain timer when it only breathes: `.animation` wakes up for every screen refresh, drawn
                // or not.
                if keeper.isAwake, keeper.rate <= 10 {
                    TimelineView(.periodic(from: Self.start, by: keeper.interval)) {
                        picture($0.date, g.size)
                    }
                } else {
                    TimelineView(.animation(minimumInterval: keeper.interval, paused: !keeper.isAwake)) {
                        picture($0.date, g.size)
                    }
                }
            }
            // Room for big jumps, behind the text.
            .frame(width: keeper.isRoomy ? max(room, g.size.width) : g.size.width + 90)
            .frame(width: g.size.width, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { touch(from: $0.startLocation, to: $0.location, in: g.size) }
                    .updating($touching) { _, on, _ in on = true }
            )
            .onChange(of: touching) { _, on in if !on { finish() } }  // also when the system cancels the drag
        }
        .background(WindowFinder { keeper.watch($0) })
        .accessibilityElement().accessibilityLabel("A bunny").accessibilityValue(described)
        .accessibilityAddTraits(.isImage)
        .accessibilityActions {
            ForEach(keeper.loads.values.sorted { $0.share > $1.share }) { l in
                Button(l.canBeKicked ? "Kick out \(l.name)…" : "\(l.fix.title)…") { keeper.ask(l) }
            }
        }
    }
}

private struct WindowFinder: NSViewRepresentable {
    let found: (NSWindow?) -> Void
    final class Finder: NSView {
        var found: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() {
            let w = window
            let f = found
            DispatchQueue.main.async { f?(w) }
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Finder {
        let v = Finder()
        v.found = found
        return v
    }
    func updateNSView(_ v: Finder, context: Context) {}
}
