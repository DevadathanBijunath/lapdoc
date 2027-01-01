import AppKit
import BunnyMotion
import Diagnosis
import SwiftUI

/// The desktop bunny itself: where it stands, when it is drawn, and what it carries.
/// Its notes are in DesktopNotes.swift and the mouse is in DesktopTouch.swift.
@MainActor final class DesktopStage: ObservableObject {
    /// Goes up when there is something new to draw.
    @Published private(set) var frame = 0
    @Published var isPointedAt = false
    /// Points per drawing unit.
    static let scale = 0.44
    static let size = CGSize(width: 480, height: 420)
    static let foot = CGPoint(x: 240, y: 414)
    /// Pictures a second while it only breathes.
    static let slow = 5.0
    /// Seconds it goes on breathing before it keeps quite still.
    static let breathes = 5.0

    weak var owner: DesktopBunny?
    let bunny = Bunny(mood: .healthy)
    let pile = Pile()
    let pencil = Pencil()
    private(set) var loads: [String: Load] = [:]
    var isShown = false
    /// The app that was asked to quit.
    var asked: String?
    /// The app it asks the person about.
    var question: Load?

    // Where it stands: the screen, how far along it, and the point under its feet.
    var screen: Perch.Screen?
    var home: (screen: UInt32?, along: Double) = (nil, 0.8)
    var at = CGPoint.zero

    // Its windows: the bunny itself, the whole screen for things that fly, and its paper note.
    private var panel: QuietPanel?
    var air: QuietPanel?
    var note: QuietPanel?
    var noteLeaves: Task<Void, Never>?
    private var seen: NSObjectProtocol?

    // Touching it. DesktopTouch.swift uses these.
    enum Hand { case thing(Load, Point), bunny(CGFloat) }
    var hand: Hand?
    var handStart = CGPoint.zero
    var moved = false
    var toss = Toss()
    var swing = 0.0
    var touches: [TouchPanel] = []
    var closer: TouchPanel?
    var pointer: Task<Void, Never>?
    var mouse: () -> CGPoint = { NSEvent.mouseLocation }

    // Its clock: pictures a second now, the last one, and when something last happened.
    private var timer: DispatchSourceTimer?
    private var rate = 0.0
    private var last = 0.0
    private var stirred = 0.0
    private var wake: Task<Void, Never>?
    var now: Double { ProcessInfo.processInfo.systemUptime }

    /// `--desk still`, `breathe`, `busy`, `hidden` or `typical` keeps it in one state with the main window
    /// closed, so its cost can be measured.
    let measuring = CommandLine.arguments.firstIndex(of: "--desk").map {
        CommandLine.arguments.dropFirst($0 + 1).first ?? ""
    }
    var isTrial: Bool { measuring != nil }
    /// Not a moment to change the pile.
    var isBusy: Bool { question != nil || hand != nil || pile.isInTheAir || bunny.isBraced }
    /// Near the right edge the names go on its left.
    var slipsLeft: Bool { screen.map { at.x > $0.frame.maxX - 230 } ?? false }

    func setCalm(_ on: Bool) {
        bunny.calm = on
        pile.calm = on
        stir()
    }

    // MARK: - On and off

    func show(_ on: Bool) {
        guard on != isShown else { return }
        isShown = on
        if on {
            if panel == nil { build() }
            stand()
            move()
            panel?.alphaValue = 0
            panel?.orderFrontRegardless()
            fade(to: 1)
            stir()
        } else {
            rest()
            hand = nil
            question = nil
            isPointedAt = false
            bunny.gaze = nil
            for i in pile.items where [.held, .aside].contains(i.phase) && i.id != asked {
                pile.putBack(i.id)
            }
            closeNote()
            dropAir()
            panel?.orderOut(nil)
            layTouches()
        }
    }
    private func fade(to a: Double) {
        let p = panel
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.35
            p?.animator().alphaValue = a
        }
    }
    func cheer() {
        if !bunny.calm { bunny.play(.binky) }
        stir()
    }
    func close() {
        show(false)
        panel = nil
        asked = nil
        touches = []
        closer = nil
        loads = [:]
        pile.clear()
        bunny.setMood(.healthy, now: true)
        if let seen { NotificationCenter.default.removeObserver(seen) }
        seen = nil
    }
    private func build() {
        let p = QuietPanel.make(NSHostingView(rootView: DesktopView(stage: self)), clicks: false)
        p.title = "LapDoc's bunny"
        seen = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: p, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.isVisible { self.stir() } else { self.rest() }
            }
        }
        panel = p
    }
    var isVisible: Bool { isShown && (measuring != nil || panel?.occlusionState.contains(.visible) ?? false) }

    // MARK: - Where it stands

    static var screens: [Perch.Screen] {
        NSScreen.screens.map {
            .init(
                id: ($0.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0,
                frame: $0.frame, free: $0.visibleFrame)
        }
    }
    func stand() {
        guard hand == nil,
            let place = Perch.stand(on: home.screen, along: home.along, screens: Self.screens),
            place.screen != screen || place.foot != at
        else { return }
        screen = place.screen
        at = place.foot
        move()
    }
    /// Puts the window where it stands, and tells the pile where the edges of the screen are.
    func move() {
        guard let edges = screen?.frame else { return }
        let corner = CGPoint(x: at.x - Self.foot.x, y: at.y - (Self.size.height - Self.foot.y))
        panel?.setFrame(CGRect(origin: corner, size: Self.size), display: false)
        let k = Self.scale
        pile.room = .init(
            left: (edges.minX - at.x) / k, right: (edges.maxX - at.x) / k, top: -(edges.maxY - at.y) / k)
        layTouches()
    }

    // MARK: - Time

    /// Something happened, so it moves for a while.
    func stir() {
        stirred = now
        bunny.isQuiet = false
        guard isVisible else { return }
        wake?.cancel()
        wake = nil
        run(at: max(rate, 30))
    }
    private func rest() {
        timer?.cancel()
        timer = nil
        rate = 0
        wake?.cancel()
        wake = nil
    }
    private func run(at r: Double) {
        guard r != rate || timer == nil else { return }
        if timer == nil { last = now }
        timer?.cancel()
        rate = r
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + 1 / r, repeating: 1 / r, leeway: .milliseconds(r < 10 ? 40 : 1))
        t.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.tick() } }
        t.resume()
        timer = t
    }
    private func tick() {
        let time = now
        var left = min(time - last, 0.25)
        last = time
        while left > 0 {
            let h = min(left, 1.0 / 30)
            bunny.step(h)
            pile.step(h, on: bunny)
            left -= h
        }
        if measuring == "busy", bunny.action == nil {
            bunny.play([.hop, .thump, .look, .boop].randomElement()!)
        }
        frame &+= 1
        layTouches()
        if pile.isInTheAir { raiseAir() } else if air != nil, hand == nil { dropAir() }

        // It moves, then it only breathes, then it sleeps. Each needs fewer pictures.
        let isBreathing = time - stirred < Self.breathes || measuring == "breathe"
        if !isBreathing, time - stirred > Self.breathes, hand == nil, measuring != "busy" {
            bunny.isQuiet = true
        }
        let forPile = pile.speed > 90 ? 60.0 : pile.speed > 32 || pile.isWaiting ? 30 : 0
        let lively = max(bunny.picturesPerSecond, forPile)
        if lively > 10 {
            run(at: lively)
        } else if isBreathing || hand != nil {
            run(at: Self.slow)
        } else {
            sleepAWhile()
        }
    }
    /// Quite still, and drawing nothing, until something happens or it feels like moving.
    private func sleepAWhile() {
        rest()
        guard measuring != "still", !bunny.calm else { return }
        let pause = Double.random(in: 30...60)
        wake = Task { [weak self] in
            try? await Task.sleep(for: .seconds(pause), tolerance: .seconds(5))
            guard !Task.isCancelled, let self, isVisible else { return }
            wake = nil
            bunny.fidget()
            last = now
            stirred = now - Self.breathes + 0.5
            run(at: 30)
        }
    }

    // MARK: - What it carries

    func carry(_ new: DesktopPile) {
        loads = Dictionary(new.apps.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let mood = Bunny.Mood(new.mood)
        if mood != bunny.mood { bunny.setMood(mood, joy: false) }
        pile.update(new.apps.map { ($0.id, $0.share, Pile.half($0.share), $0.isBusy) })
        if bunny.calm {  // eight seconds at once, so everything is already in place
            for _ in 0..<480 {
                bunny.step(1.0 / 60)
                pile.step(1.0 / 60, on: bunny)
            }
        }
        stir()
    }
    /// It went by itself.
    func left(_ id: String) {
        if question?.id == id {
            closeNote()
            question = nil
        }
        pile.remove(id)
        stir()
    }

    /// Which way it kicks: towards the far edge.
    var side: Double { screen.map { at.x < $0.frame.midX ? 1 : -1 } ?? 1 }
    /// It really closed.
    func closed(_ id: String) {
        asked = nil
        closeNote()
        guard isShown else {
            bunny.relax()  // nobody is looking
            return pile.forget(id)
        }
        switch pile.items.first(where: { $0.id == id })?.phase {
        case .stacked, .waiting:
            pile.kick(id, side: side)
            if bunny.calm { bunny.relax() } else { bunny.kick(side: side) }
        case .held, .aside:
            pile.sendOff(id)
            bunny.relax()
            if !bunny.calm { bunny.poke() }
        case .flying, .leaving, nil: bunny.relax()
        }
        stir()
    }
    /// It is still open.
    func stayed(_ id: String) {
        bunny.relax()
        pile.putBack(id)
        stir()
    }
}
