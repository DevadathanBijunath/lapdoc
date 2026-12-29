import AppKit
import BunnyMotion
import Diagnosis
import SwiftUI

extension Bunny.Mood {
    init(_ m: Mood) {
        switch m {
        case .healthy: self = .healthy
        case .tired: self = .tired
        case .sick: self = .sick
        case .verySick: self = .verySick
        case .sleeping: self = .sleeping
        }
    }
}

/// Runs the bunny and decides how often it needs drawing. This app must not slow a slow Mac, so:
/// 60 pictures a second only for jumps and pulls, 30 for small movements, 10 while it just breathes, none when nobody can see it.
@MainActor final class BunnyKeeper: ObservableObject {
    @Published private(set) var rate = 10.0
    @Published private(set) var isAwake = true
    /// True while something is off the pile, when it may go anywhere in the window.
    @Published private(set) var isRoomy = false
    private var isDragging = false { didSet { updateRoom() } }
    let bunny: Bunny, pencil = Pencil(), pile = Pile()
    private(set) var loads: [String: Load] = [:]
    /// Asks the person about something they pulled off the pile.
    var ask: (Load) -> Void = { _ in }
    private var last: Date?, owedJump = false
    /// `--measure asleep`, `typical` or `busy`: keeps drawing behind other windows, so its cost can be measured.
    /// `busy` is the worst case, one movement after another.
    private let measuring = CommandLine.arguments.firstIndex(of: "--measure").map { CommandLine.arguments.dropFirst($0 + 1).first ?? "typical" }
    private weak var window: NSWindow?
    private var watchers: [NSObjectProtocol] = []

    init(mood: Mood) { bunny = Bunny(mood: .init(mood)) }

    var interval: Double { 1 / rate }

    func advance(to now: Date) {
        defer { last = now }
        guard isAwake, let last else { return }
        if measuring == "busy", bunny.action == nil { bunny.play([.binky, .hop, .groom, .wave, .look].randomElement()!) }
        let dt = now.timeIntervalSince(last)
        bunny.step(dt); pile.step(dt, on: bunny)
        let wanted = max(bunny.picturesPerSecond, pile.speed > 90 ? 60 : pile.speed > 32 || pile.isWaiting ? 30 : 10)
        if isRoomy != (isDragging || pile.isInTheAir) { Task { @MainActor in self.updateRoom() } }
        if wanted != rate { Task { @MainActor in if self.rate != wanted { self.rate = wanted } } }
    }
    private func updateRoom() { let now = isDragging || pile.isInTheAir; if now != isRoomy { isRoomy = now } }
    /// A full disk isn't a share of memory, so it is drawn at one size, larger when it is the main problem.
    static func half(_ l: Load, of d: Diagnosis) -> Double { l.kind == .disk ? (d.lead?.cause == .diskFull ? 64 : 42) : Pile.half(l.share) }
    /// Called for anything the person or the app does to it, so the reaction is not held back by the slow rate.
    private func stir() { rate = max(rate, 30) }

    func show(_ phase: Model.Phase) {
        let calm = bunny.calm
        switch phase {
        case .ready: bunny.setMood(.sleeping, now: !isAwake); pile.clear()
        case .checking:
            for i in pile.items { pile.remove(i.id) }
            
            bunny.setMood(.healthy, now: !isAwake || calm, joy: false)      // awake, but not celebrating yet
            bunny.onlyIdle = .earFlick      // its eyes are on the pencil
            if !calm { bunny.play(.look) }
        case .done(let d):
            bunny.onlyIdle = nil
            let mood = Bunny.Mood(d.mood)
            if mood != bunny.mood { bunny.setMood(mood, now: !isAwake) }
            loads = Dictionary(d.pile.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            pile.drop(d.pile.map { ($0.id, $0.share, Self.half($0, of: d), $0.isBusy) }, after: mood == .healthy && !calm ? 2.1 : 0.3)
            if calm { for _ in 0..<480 { bunny.step(1.0 / 60); pile.step(1.0 / 60, on: bunny) } }     // already in place
            if mood == .healthy, !calm { if isAwake { bunny.play(.binky) } else { owedJump = true } }
        }
        stir()
        if !isAwake { objectWillChange.send() }     // one new still picture
    }
    func setCalm(_ on: Bool) { bunny.calm = on; pile.calm = on }

    // MARK: - Touch

    func look(at p: Point?) {
        let gaze = p.map { Point(min(1, max(-1, $0.x / 230)), min(1, max(-1, ($0.y + 130) / 230))) }
        guard gaze != bunny.gaze else { return }
        bunny.gaze = gaze
        if gaze == nil { bunny.lookAhead() }
        stir()
    }
    func pull(_ d: Point) { bunny.pull(d); stir() }
    func letGo() { bunny.letGo(); stir() }
    func poke() { bunny.poke(); stir() }

    // MARK: - The pile

    func thing(at p: Point) -> Load? { pile.hit(p).flatMap { loads[$0] } }
    func drag(_ l: Load, to p: Point) { pile.hold(l.id, at: p); if !isDragging { isDragging = true }; stir() }
    func drop(_ l: Load, speed: Point) { let out = pile.release(l.id, speed: speed); isDragging = false; if out { ask(l) }; stir() }
    func putBack(_ id: String) { pile.putBack(id); stir() }
    func item(_ id: String) -> Pile.Item? { pile.items.first { $0.id == id } }
    /// The person said yes, and the app was asked. Nothing flies until it has really closed.
    func brace(_ id: String) { if item(id)?.phase == .stacked { bunny.brace(side: 1); stir() } }
    /// It really closed.
    func closed(_ id: String) {
        switch item(id)?.phase {
        case .stacked, .waiting: pile.kick(id, side: 1); if bunny.calm { bunny.relax() } else { bunny.kick(side: 1) }
        case .held, .aside: pile.sendOff(id); bunny.relax(); if !bunny.calm { bunny.poke() }
        case .flying, .leaving, nil: bunny.relax()
        }
        stir()
    }
    func stayed(_ id: String) { bunny.relax(); pile.putBack(id); stir() }

    // MARK: - Resting when nobody can see it

    func watch(_ w: NSWindow?) {
        guard w !== window else { return }
        watchers.forEach(NotificationCenter.default.removeObserver); watchers = []
        window = w; if Trying.act != nil { w?.level = .floating }      // so it can be filmed
        guard let w else { return }
        let names: [(Notification.Name, Any?)] = [
            (NSApplication.didBecomeActiveNotification, nil), (NSApplication.didResignActiveNotification, nil),
            (NSApplication.didHideNotification, nil), (NSApplication.didUnhideNotification, nil),
            (NSWindow.didMiniaturizeNotification, w), (NSWindow.didDeminiaturizeNotification, w), (NSWindow.didChangeOcclusionStateNotification, w),
        ]
        watchers = names.map { name, object in
            NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        refresh()
    }
    private func refresh() {
        guard let window else { return }
        let awake = measuring != nil || NSApp.isActive && !NSApp.isHidden && !window.isMiniaturized && window.occlusionState.contains(.visible)
        guard awake != isAwake else { return }
        last = nil
        if !awake { bunny.letGo(); isDragging = false; for i in pile.items where i.phase == .held { pile.putBack(i.id) } }
        isAwake = awake
        if awake { if owedJump, bunny.mood == .healthy { bunny.play(.binky) }; owedJump = false; stir() }
    }
}

struct BunnyStage: View {
    @ObservedObject var keeper: BunnyKeeper
    /// Points per drawing unit, and where the floor is.
    static func scale(_ s: CGSize) -> CGFloat { min(s.width / 520, s.height / 815) }
    static func floor(_ s: CGSize) -> CGPoint { CGPoint(x: s.width * 0.44, y: s.height * 0.885) }
    static func units(_ p: CGPoint, in s: CGSize) -> Point {
        let k = scale(s), f = floor(s)
        return Point((p.x - f.x) / k, (p.y - f.y) / k)
    }
    @GestureState private var touching = false
    @State private var grabbed: Bool?
    @State private var pulling = false
    @State private var taken: (load: Load, from: Point)?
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
            let k = Self.scale(size), f = Self.floor(size)
            keeper.pile.room = .init(left: -f.x / k, right: (max(room, size.width) - f.x) / k, top: -f.y / k)
            let jolt = PileDrawing.jolt(keeper.pile, keeper.bunny.t)
            context.translateBy(x: f.x + jolt.x, y: f.y + jolt.y); context.scaleBy(x: k, y: k)
            BunnyDrawing(b: keeper.bunny, pencil: keeper.pencil, c: context, loaded: !keeper.pile.isEmpty).draw()
            let things = PileDrawing(pile: keeper.pile, loads: keeper.loads, pencil: keeper.pencil, frame: keeper.bunny.wobbleFrame, c: context, wholeNames: true)
            things.draw(); things.cracks(px: 1 / k)
        }
    }

    private func finish() {
        if let taken { if moved { keeper.drop(taken.load, speed: toss.speed(at: ProcessInfo.processInfo.systemUptime)) } else { keeper.ask(taken.load) } } else if pulling { keeper.letGo() } else if grabbed == true { keeper.poke() }
        grabbed = nil; pulling = false; taken = nil; moved = false; toss = Toss()
    }

    var body: some View {
        GeometryReader { g in
            ZStack {        // not a Group: switching timers inside one would cancel a drag
                // A plain timer when it only breathes: `.animation` wakes up for every screen refresh, drawn or not.
                if keeper.isAwake, keeper.rate <= 10 {
                    TimelineView(.periodic(from: Self.start, by: keeper.interval)) { picture($0.date, g.size) }
                } else {
                    TimelineView(.animation(minimumInterval: keeper.interval, paused: !keeper.isAwake)) { picture($0.date, g.size) }
                }
            }
            .frame(width: keeper.isRoomy ? max(room, g.size.width) : g.size.width + 90)       // room for big jumps, behind the text
            .frame(width: g.size.width, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                guard !isAsking else { return }
                if grabbed == nil, taken == nil, let l = keeper.thing(at: Self.units(v.startLocation, in: g.size)) {
                    let at = keeper.pile.items.first { $0.id == l.id }!.at
                    taken = (l, at - Self.units(v.startLocation, in: g.size))
                }
                if let taken {
                    let p = Self.units(v.location, in: g.size)
                    toss.add(p, at: ProcessInfo.processInfo.systemUptime)
                    if abs(v.translation.width) + abs(v.translation.height) > 4 { moved = true }
                    if moved { keeper.drag(taken.load, to: p + taken.from) }
                    return
                }
                if grabbed == nil { let p = Self.units(v.startLocation, in: g.size); grabbed = abs(p.x) < 200 && p.y > -400 && p.y < 30 }
                guard grabbed == true else { return }
                let k = Self.scale(g.size), d = Point(v.translation.width / k, v.translation.height / k)
                if abs(d.x) + abs(d.y) > 8 { pulling = true }
                if pulling { keeper.pull(d) }
            }.updating($touching) { _, on, _ in on = true })
            .onChange(of: touching) { _, on in if !on { finish() } }     // also when the system cancels the drag
        }
        .background(WindowFinder { keeper.watch($0) })
        .accessibilityElement().accessibilityLabel("A bunny").accessibilityValue(described)
        .accessibilityAddTraits(.isImage)
        .accessibilityActions { ForEach(keeper.loads.values.sorted { $0.share > $1.share }) { l in Button(l.canBeKicked ? "Kick out \(l.name)…" : "\(l.fix.title)…") { keeper.ask(l) } } }
    }
}

private struct WindowFinder: NSViewRepresentable {
    let found: (NSWindow?) -> Void
    final class Finder: NSView {
        var found: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() { let w = window, f = found; DispatchQueue.main.async { f?(w) } }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Finder { let v = Finder(); v.found = found; return v }
    func updateNSView(_ v: Finder, context: Context) {}
}

/// Every mood and movement on one sheet, for checking the drawing: `--bunny-sheet file.png`.
struct BunnySheet: View {
    static let shots: [(Bunny.Mood, Move?, Double)] = Bunny.Mood.allCases.map { ($0, nil, 1.2) } + [
        (.healthy, .binky, 0.36), (.healthy, .binky, 0.55), (.healthy, .binky, 0.86), (.healthy, .hop, 0.25), (.healthy, .look, 0.7),
        (.healthy, .earFlick, 0.12), (.healthy, .groom, 1.0), (.healthy, .thump, 0.1), (.healthy, .boop, 0.15), (.healthy, .wave, 0.9),
        (.tired, .yawn, 1.1), (.tired, .nod, 1.6), (.sick, .sneeze, 1.05), (.sick, .sneeze, 1.22), (.sick, .shiver, 0.5),
        (.verySick, .peek, 0.7), (.verySick, .sigh, 1.1), (.sleeping, .stir, 0.5), (.sleeping, .dream, 0.35),
    ]
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(300), spacing: 0), count: 5), spacing: 0) {
            ForEach(Self.shots.indices, id: \.self) { i in cell(Self.shots[i]) }
            Canvas { c, s in
                let b = Bunny(rand: { 0.6 }); b.pull(Point(90, -150)); for _ in 0..<40 { b.step(1.0 / 60) }
                paint(b, c, s)
            }.frame(width: 300, height: 330)
        }
        .frame(width: 1500).background(Scenery.day.sky)
    }
    private func cell(_ s: (Bunny.Mood, Move?, Double)) -> some View {
        Canvas { c, size in
            let b = Bunny(mood: s.0, rand: { 0.6 })
            if let m = s.1 { b.play(m) }
            for _ in 0..<Int(s.2 * 60) { b.step(1.0 / 60) }
            paint(b, c, size)
        }
        .frame(width: 300, height: 330)
        .overlay(alignment: .bottom) { Text(s.1.map { "\($0.rawValue) \(s.2)" } ?? s.0.rawValue).font(.system(size: 13)).foregroundStyle(Look.ink).padding(6) }
    }
    private func paint(_ b: Bunny, _ c: GraphicsContext, _ s: CGSize) {
        var c = c
        c.translateBy(x: s.width / 2, y: s.height * 0.86); c.scaleBy(x: 0.6, y: 0.6)
        BunnyDrawing(b: b, pencil: Pencil(), c: c).draw()
    }
}
