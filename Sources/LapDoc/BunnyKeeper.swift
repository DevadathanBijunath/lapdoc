import AppKit
import BunnyMotion
import Diagnosis
import SwiftUI

/// The answer's mood, as the bunny's mood.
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

/// Runs the bunny in the window and decides how often it needs drawing. This app must not slow a slow Mac,
/// so:
/// 60 pictures a second only for jumps and pulls, 30 for small movements, 10 while it just breathes,
/// none when nobody can see it.
@MainActor final class BunnyKeeper: ObservableObject {
    @Published private(set) var rate = 10.0
    @Published private(set) var isAwake = true
    /// True while something is off the pile, when it may go anywhere in the window.
    @Published private(set) var isRoomy = false
    private var isDragging = false { didSet { updateRoom() } }
    let bunny: Bunny
    let pencil = Pencil()
    let pile = Pile()
    private(set) var loads: [String: Load] = [:]
    /// Asks the person about something they pulled off the pile.
    var ask: (Load) -> Void = { _ in }
    private var last: Date?
    /// It got better while nobody could see it, so the happy jump comes later.
    private var owedJump = false
    /// `--measure asleep`, `typical` or `busy`: keeps drawing behind other windows, so its cost can be
    /// measured.
    /// `busy` is the worst case, one movement after another.
    private let measuring = CommandLine.arguments.firstIndex(of: "--measure").map {
        CommandLine.arguments.dropFirst($0 + 1).first ?? "typical"
    }
    private weak var window: NSWindow?
    private var watchers: [NSObjectProtocol] = []

    init(mood: Mood) { bunny = Bunny(mood: .init(mood)) }

    var interval: Double { 1 / rate }

    func advance(to now: Date) {
        defer { last = now }
        guard isAwake, let last else { return }
        if measuring == "busy", bunny.action == nil {
            bunny.play([.binky, .hop, .groom, .wave, .look].randomElement()!)
        }
        let dt = now.timeIntervalSince(last)
        bunny.step(dt)
        pile.step(dt, on: bunny)
        let forPile = pile.speed > 90 ? 60.0 : pile.speed > 32 || pile.isWaiting ? 30 : 10
        let wanted = max(bunny.picturesPerSecond, forPile)
        // This runs while the window is being drawn, so what others watch may only change after it.
        if isRoomy != (isDragging || pile.isInTheAir) { Task { @MainActor in self.updateRoom() } }
        if wanted != rate { Task { @MainActor in if self.rate != wanted { self.rate = wanted } } }
    }
    private func updateRoom() {
        let needsRoom = isDragging || pile.isInTheAir
        if needsRoom != isRoomy { isRoomy = needsRoom }
    }
    /// A full disk isn't a share of memory, so it is drawn at one size, larger when it is the main problem.
    static func half(_ l: Load, of d: Diagnosis) -> Double {
        l.kind == .disk ? (d.lead?.cause == .diskFull ? 64 : 42) : Pile.half(l.share)
    }
    /// Called for anything the person or the app does to it, so the reaction is not held back by the slow
    /// rate.
    private func stir() { rate = max(rate, 30) }

    func show(_ phase: Model.Phase) {
        let calm = bunny.calm
        switch phase {
        case .ready:
            bunny.setMood(.sleeping, now: !isAwake)
            pile.clear()
        case .checking:
            for i in pile.items { pile.remove(i.id) }
            bunny.setMood(.healthy, now: !isAwake || calm, joy: false)  // awake, but not celebrating yet
            bunny.onlyIdle = .earFlick  // its eyes are on the pencil
            if !calm { bunny.play(.look) }
        case .done(let d): show(d)
        }
        stir()
        if !isAwake { objectWillChange.send() }  // one new still picture
    }
    private func show(_ d: Diagnosis) {
        let calm = bunny.calm
        let mood = Bunny.Mood(d.mood)
        bunny.onlyIdle = nil
        if mood != bunny.mood { bunny.setMood(mood, now: !isAwake) }
        loads = Dictionary(d.pile.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // When all is well it jumps first.
        let jumps = mood == .healthy && !calm
        pile.drop(
            d.pile.map { ($0.id, $0.share, Self.half($0, of: d), $0.isBusy) }, after: jumps ? 2.1 : 0.3)
        if calm {  // eight seconds at once, so everything is already in place
            for _ in 0..<480 {
                bunny.step(1.0 / 60)
                pile.step(1.0 / 60, on: bunny)
            }
        }
        if jumps { if isAwake { bunny.play(.binky) } else { owedJump = true } }
    }
    func setCalm(_ on: Bool) {
        bunny.calm = on
        pile.calm = on
    }

    // MARK: - Touch

    func look(at p: Point?) {
        let gaze = p.map { Point(min(1, max(-1, $0.x / 230)), min(1, max(-1, ($0.y + 130) / 230))) }
        guard gaze != bunny.gaze else { return }
        bunny.gaze = gaze
        if gaze == nil { bunny.lookAhead() }
        stir()
    }
    func pull(_ d: Point) {
        bunny.pull(d)
        stir()
    }
    func letGo() {
        bunny.letGo()
        stir()
    }
    func poke() {
        bunny.poke()
        stir()
    }

    // MARK: - The pile

    func thing(at p: Point) -> Load? { pile.hit(p).flatMap { loads[$0] } }
    func drag(_ l: Load, to p: Point) {
        pile.hold(l.id, at: p)
        if !isDragging { isDragging = true }
        stir()
    }
    func drop(_ l: Load, speed: Point) {
        let out = pile.release(l.id, speed: speed)
        isDragging = false
        if out { ask(l) }
        stir()
    }
    func putBack(_ id: String) {
        pile.putBack(id)
        stir()
    }
    func item(_ id: String) -> Pile.Item? { pile.items.first { $0.id == id } }
    /// The person said yes, and the app was asked. Nothing flies until it has really closed.
    func brace(_ id: String) {
        if item(id)?.phase == .stacked {
            bunny.brace(side: 1)
            stir()
        }
    }
    /// It really closed.
    func closed(_ id: String) {
        switch item(id)?.phase {
        case .stacked, .waiting:
            pile.kick(id, side: 1)
            if bunny.calm { bunny.relax() } else { bunny.kick(side: 1) }
        case .held, .aside:
            pile.sendOff(id)
            bunny.relax()
            if !bunny.calm { bunny.poke() }
        case .flying, .leaving, nil: bunny.relax()
        }
        stir()
    }
    func stayed(_ id: String) {
        bunny.relax()
        pile.putBack(id)
        stir()
    }

    // MARK: - Resting when nobody can see it

    func watch(_ w: NSWindow?) {
        guard w !== window else { return }
        watchers.forEach(NotificationCenter.default.removeObserver)
        watchers = []
        window = w
        if Trying.act != nil { w?.level = .floating }  // so it can be filmed
        guard let w else { return }
        let names: [(Notification.Name, Any?)] = [
            (NSApplication.didBecomeActiveNotification, nil),
            (NSApplication.didResignActiveNotification, nil),
            (NSApplication.didHideNotification, nil), (NSApplication.didUnhideNotification, nil),
            (NSWindow.didMiniaturizeNotification, w), (NSWindow.didDeminiaturizeNotification, w),
            (NSWindow.didChangeOcclusionStateNotification, w),
        ]
        watchers = names.map { name, object in
            NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        refresh()
    }
    private func refresh() {
        guard let window else { return }
        let awake =
            measuring != nil
            || NSApp.isActive && !NSApp.isHidden && !window.isMiniaturized
                && window.occlusionState.contains(.visible)
        guard awake != isAwake else { return }
        last = nil
        if !awake {
            bunny.letGo()
            isDragging = false
            for i in pile.items where i.phase == .held { pile.putBack(i.id) }
        }
        isAwake = awake
        if awake {
            if owedJump, bunny.mood == .healthy { bunny.play(.binky) }
            owedJump = false
            stir()
        }
    }
}
