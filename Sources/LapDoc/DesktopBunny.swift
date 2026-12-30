import AppKit
import BunnyMotion
import Diagnosis
import SwiftUI
import SystemReader

/// The bunny comes to the bottom of the screen when something is urgent, with the biggest apps on its head, and leaves again by itself.
/// `Watching` decides when. Between visits nothing here runs.
@MainActor final class DesktopBunny: ObservableObject {
    static let shared = DesktopBunny()
    private static let spot = "desktopBunnySpot"
    /// It leaves after this many seconds when nobody takes any notice, and doesn't come out with readings older than `stale`.
    private static let waits = 60.0, stale = 180.0
    private static let args = CommandLine.arguments, isTrial = args.contains("--desktop")      // `--desktop` brings it at once, urgent or not

    @Published private(set) var isVisiting = false
    /// For the menu.
    @Published private(set) var apps: [Load] = []
    private var line = ""
    var openLapDoc: () -> Void = {}

    let stage = DesktopStage()
    private var watchers: [(NotificationCenter, NSObjectProtocol)] = [], waiting: Task<Void, Never>?, ignored = 0.0
    private var isLocked = false, isAsleep = false, isCovered = false, isReading = false, lastRead = -Double.infinity, readAgain: Task<Void, Never>?
    private var example: Example? { Example.named(in: Self.args) }
    private var closedExamples: Set<String> = []
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    func begin() {
        guard Self.isTrial else { return }
        Task {
            let m: Measurements
            if let example { m = example.readings } else { m = Trying.limit(await Task.detached(priority: .utility) { await SystemReader.measure() }.value) }
            come(DesktopPile(m)); tryIt()
        }
    }

    /// `more` replaces what it says about the biggest app, when a closer look found something better to do than closing it.
    func come(_ p: DesktopPile, more: String? = nil) {
        guard !isVisiting else { return }
        isVisiting = true; ignored = 0; lastRead = now
        start()
        apps = p.apps; line = more ?? p.line
        stage.carry(p); if stage.measuring == nil || Trying.act != nil { stage.say(line, for: more == nil ? 9 : 16) }
        waiting = Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(1), tolerance: .seconds(0.3))
                guard !Task.isCancelled, let self else { return }
                if !stage.isVisible { if now - lastRead > Self.stale { return leave() } }       // too late to be news
                else if stage.isBusy || stage.isPointedAt || stage.asked != nil || isReading || stage.measuring != nil { ignored = 0 }
                else { ignored += 1; if ignored >= Self.waits { return leave() } }
            }
        }
    }
    func repeatIt() { stage.say(line, for: 9) }
    /// Off it goes, until the next time something is urgent.
    func leave() {
        guard isVisiting else { return }
        isVisiting = false; stop()
        if Self.isTrial { NSApp.terminate(nil) }
    }
    private func leave(after seconds: Double) {
        readAgain?.cancel()
        readAgain = Task { try? await Task.sleep(for: .seconds(seconds)); if !Task.isCancelled { leave() } }
    }
    /// They said no, so it doesn't hang about.
    func kept() { leave(after: 2.5) }

    private func start() {
        stage.owner = self
        if let s = UserDefaults.standard.array(forKey: Self.spot) as? [Double], s.count == 2 { stage.home = (UInt32(s[0]), s[1]) }
        let work = NSWorkspace.shared.notificationCenter, all = DistributedNotificationCenter.default(), mine = NotificationCenter.default
        func on(_ c: NotificationCenter, _ n: Notification.Name, _ f: @escaping @MainActor (Notification) -> Void) {
            watchers.append((c, c.addObserver(forName: n, object: nil, queue: .main) { note in MainActor.assumeIsolated { f(note) } }))
        }
        on(all, .init("com.apple.screenIsLocked")) { [weak self] _ in self?.isLocked = true; self?.refresh() }
        on(all, .init("com.apple.screenIsUnlocked")) { [weak self] _ in self?.isLocked = false; self?.refresh() }
        for n in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] { on(work, n) { [weak self] _ in self?.isAsleep = true; self?.refresh() } }
        for n in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] { on(work, n) { [weak self] _ in self?.isAsleep = false; self?.refresh() } }
        on(work, NSWorkspace.activeSpaceDidChangeNotification) { [weak self] _ in self?.lookAround() }
        on(work, NSWorkspace.didActivateApplicationNotification) { [weak self] _ in self?.lookAround() }
        on(work, NSWorkspace.didTerminateApplicationNotification) { [weak self] n in
            if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, let id = a.bundleIdentifier { self?.left(id) }
        }
        on(work, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification) { [weak self] _ in self?.stage.setCalm(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) }
        on(mine, NSApplication.didChangeScreenParametersNotification) { [weak self] _ in self?.stage.stand(); self?.lookAround() }
        stage.setCalm(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || Self.args.contains("--calm"))
        isLocked = !stage.isTrial && (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
        lookAround(); refresh()
        if stage.isTrial { Task { try? await Task.sleep(for: .seconds(1)); NSApp.windows.filter(\.canBecomeMain).forEach { $0.close() } } }
    }
    private func stop() {
        waiting?.cancel(); waiting = nil; readAgain?.cancel()
        watchers.forEach { $0.0.removeObserver($0.1) }; watchers = []
        stage.close(); apps = []; isCovered = false; isLocked = false; isAsleep = false
    }

    private func refresh() {
        stage.show(isVisiting && !isLocked && !isAsleep && !isCovered)
    }
    /// Steps aside for anything that covers the whole screen. Looked at only when the front app or the space changes.
    private func lookAround() {
        stage.stand()
        guard isVisiting, let s = stage.screen else { return }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let top = NSScreen.screens.first?.frame.maxY ?? 0, full = CGRect(x: s.frame.minX, y: top - s.frame.maxY, width: s.frame.width, height: s.frame.height)
        isCovered = list.contains { w in
            guard w[kCGWindowOwnerPID as String] as? Int32 != getpid(), (w[kCGWindowLayer as String] as? Int ?? 0) == 0, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.5,
                  let b = (w[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }) else { return false }
            return b.insetBy(dx: -1, dy: -1).contains(full)
        }
        refresh()
    }

    // MARK: - Readings

    /// Only after an app has closed, to see whether that was enough.
    private func read() {
        guard isVisiting, stage.isVisible, !isReading, !stage.isBusy else { return }
        isReading = true; lastRead = now
        Task {
            let m: Measurements
            if let example { m = example.readings(without: closedExamples) } else { m = Trying.limit(await Task.detached(priority: .utility) { await SystemReader.measure() }.value) }
            isReading = false
            guard isVisiting else { return }
            guard !stage.isBusy else { return again(after: 10) }
            let d = Diagnoser.diagnose(m), p = DesktopPile(m)
            stage.carry(p); apps = p.apps; ignored = 0
            if p.isWorthAVisit { line = p.line; return stage.say(line) }
            line = d.verdict == .healthy && d.couldNotCheck.isEmpty ? "I looked again, and your Mac is coping now. Bye!" : d.isUrgent ? "It's still slow, but closing one of these won't fix it. Open LapDoc to see why." : "It's not urgent any more. Bye!"
            if d.verdict == .healthy { stage.cheer() }
            stage.say(line); leave(after: 6)
        }
    }
    private func again(after seconds: Double) {
        readAgain?.cancel()
        readAgain = Task { try? await Task.sleep(for: .seconds(seconds)); if !Task.isCancelled { read() } }
    }
    /// An app closed by itself, or was quit some other way. It just leaves; nobody kicked it.
    private func left(_ id: String) {
        guard example == nil, stage.asked != id, NSRunningApplication.runningApplications(withBundleIdentifier: id).allSatisfy(\.isTerminated) else { return }
        if apps.contains(where: { $0.id == id }) { again(after: 5) }
        forget(id); stage.left(id)
    }
    /// What it said may not be true any more, so it says nothing about it until the next reading.
    private func forget(_ id: String) {
        guard apps.contains(where: { $0.id == id }) else { return }
        apps.removeAll { $0.id == id }; line = "Something closed. I'll look again in a moment."
    }

    // MARK: - Kicking

    /// From the menu, so the note may take the keyboard: Return is yes, Escape is no.
    func ask(_ l: Load) { stage.ask(l, keyboard: true) }

    func agreed(_ l: Load) {
        guard case .quitApp(let id, let name) = l.fix.action else { return }
        let news: (Leaving.News) -> Void = { [weak self] n in
            guard let self else { return }
            switch n {
            case .closed: forget(id); stage.closed(id); Quitter.say("\(name) has closed."); again(after: 8)
            case .stillOpen: stage.stayed(id); stage.say(Quitter.stillOpen(name)); Quitter.say(Quitter.stillOpen(name))
            }
        }
        guard example == nil else {
            closedExamples.insert(id)
            Task { try? await Task.sleep(for: .seconds(0.9)); news(.closed) }
            return
        }
        Quitter.ask(id, name, news: news)
    }
    func remember(_ screen: UInt32, _ along: Double) { if !Self.isTrial { UserDefaults.standard.set([Double(screen), along], forKey: Self.spot) } }

    private func tryIt() {
        guard let act = Trying.act, let l = apps.first else { return }
        Task {
            try? await Task.sleep(for: .seconds(5))
            await stage.play(act, l)
        }
    }
}

/// Never takes the keyboard, unless the question was asked from the menu.
private final class QuietPanel: NSPanel {
    var mayType = false
    override var canBecomeKey: Bool { mayType }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
    static func make(_ view: NSView, clicks: Bool = true) -> QuietPanel {
        let p = QuietPanel(contentRect: CGRect(origin: .zero, size: view.fittingSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.contentView = view
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.level = .floating; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .stationary]       // not .fullScreenAuxiliary: it stays out of full-screen apps
        p.animationBehavior = .none
        if !clicks { p.ignoresMouseEvents = true }
        return p
    }
}
/// Buttons work on the first click, without bringing LapDoc forward.
private final class FirstClick<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
/// An empty window over one part of the bunny or the pile. The drawing itself ignores the mouse: macOS only guesses which parts of a
/// drawing are see-through, and gets it wrong when the drawing changes.
private final class TouchPanel {
    let panel: QuietPanel
    init(_ stage: DesktopStage, closes: Bool) {
        let v = TouchView(stage, closes: closes)
        panel = QuietPanel.make(v)
        panel.ignoresMouseEvents = false        // said out loud, or an empty window lets clicks through
        panel.setAccessibilityElement(false)
        if closes { v.toolTip = "Hide the bunny. It comes back only when something is urgent again." }
    }
    func put(_ r: CGRect) {
        let f = panel.frame
        if max(abs(f.minX - r.minX), abs(f.minY - r.minY), abs(f.width - r.width), abs(f.height - r.height)) > 1.5 { panel.setFrame(r, display: false) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }
}
private final class TouchView: NSView {
    private weak var stage: DesktopStage?
    private let closes: Bool
    init(_ stage: DesktopStage, closes: Bool) {
        self.stage = stage; self.closes = closes
        super.init(frame: CGRect(x: 0, y: 0, width: 20, height: 20))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func isAccessibilityElement() -> Bool { false }
    override func mouseMoved(with e: NSEvent) { stage?.point() }
    override func mouseEntered(with e: NSEvent) { stage?.point() }
    override func mouseExited(with e: NSEvent) { stage?.point() }
    override func mouseDown(with e: NSEvent) { if e.modifierFlags.contains(.control) { rightMouseDown(with: e) } else if !closes { stage?.press() } }
    override func mouseDragged(with e: NSEvent) { if !closes { stage?.press() } }
    override func mouseUp(with e: NSEvent) {
        if !closes { stage?.letGo() } else if bounds.contains(convert(e.locationInWindow, from: nil)) { stage?.owner?.leave() }
    }
    override func rightMouseDown(with e: NSEvent) { if let m = stage?.menu() { NSMenu.popUpContextMenu(m, with: e, for: self) } }
}

/// The windows, the drawing and the touching.
@MainActor final class DesktopStage: ObservableObject {
    /// Goes up when there is something new to draw.
    @Published private(set) var frame = 0
    @Published private(set) var isPointedAt = false
    /// Points per drawing unit.
    static let scale = 0.44
    static let size = CGSize(width: 480, height: 420), foot = CGPoint(x: 240, y: 414)
    /// Pictures a second while it only breathes, and how long it goes on breathing before it keeps quite still.
    static let slow = 5.0, breathes = 5.0

    weak var owner: DesktopBunny?
    let bunny = Bunny(mood: .healthy), pile = Pile(), pencil = Pencil()
    private(set) var loads: [String: Load] = [:], screen: Perch.Screen?, isShown = false
    /// The app that was asked to quit.
    private(set) var asked: String?
    var home: (screen: UInt32?, along: Double) = (nil, 0.8)
    private(set) var at = CGPoint.zero
    private var panel: QuietPanel?, air: QuietPanel?, note: QuietPanel?, noteLeaves: Task<Void, Never>?, touches: [TouchPanel] = [], closer: TouchPanel?, pointer: Task<Void, Never>?
    private var question: Load?, timer: DispatchSourceTimer?, rate = 0.0, last = 0.0, stirred = 0.0, wake: Task<Void, Never>?, seen: NSObjectProtocol?
    private enum Hand { case thing(Load, Point), bunny(CGFloat) }
    private var hand: Hand?, from = CGPoint.zero, moved = false, toss = Toss(), swing = 0.0
    /// `--desk still`, `breathe`, `busy`, `hidden` or `typical` keeps it in one state with the main window closed, so its cost can be measured.
    let measuring = CommandLine.arguments.firstIndex(of: "--desk").map { CommandLine.arguments.dropFirst($0 + 1).first ?? "" }
    var isTrial: Bool { measuring != nil }
    private var mouse: () -> CGPoint = { NSEvent.mouseLocation }
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    /// Not a moment to change the pile.
    var isBusy: Bool { question != nil || hand != nil || pile.isInTheAir || bunny.isBraced }
    var slipsLeft: Bool { screen.map { at.x > $0.frame.maxX - 230 } ?? false }

    func setCalm(_ on: Bool) { bunny.calm = on; pile.calm = on; stir() }

    // MARK: - On and off

    func show(_ on: Bool) {
        guard on != isShown else { return }
        isShown = on
        if on {
            if panel == nil { build() }
            stand(); move(); panel?.alphaValue = 0; panel?.orderFrontRegardless(); fade(to: 1); stir()
        } else {
            rest(); hand = nil; question = nil; isPointedAt = false; bunny.gaze = nil
            for i in pile.items where [.held, .aside].contains(i.phase) && i.id != asked { pile.putBack(i.id) }
            closeNote(); dropAir(); panel?.orderOut(nil); layTouches()
        }
    }
    private func fade(to a: Double) { let p = panel; NSAnimationContext.runAnimationGroup { $0.duration = 0.35; p?.animator().alphaValue = a } }
    func cheer() { if !bunny.calm { bunny.play(.binky) }; stir() }
    func close() {
        show(false); panel = nil; asked = nil; touches = []; closer = nil; loads = [:]; pile.clear(); bunny.setMood(.healthy, now: true)
        if let seen { NotificationCenter.default.removeObserver(seen) }; seen = nil
    }
    private func build() {
        let p = QuietPanel.make(NSHostingView(rootView: DesktopView(stage: self)), clicks: false)
        p.title = "LapDoc's bunny"
        seen = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: p, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { guard let self else { return }; if self.isVisible { self.stir() } else { self.rest() } }
        }
        panel = p
    }
    var isVisible: Bool { isShown && (measuring != nil || panel?.occlusionState.contains(.visible) ?? false) }

    // MARK: - Where it stands

    private static var screens: [Perch.Screen] {
        NSScreen.screens.map { .init(id: ($0.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0, frame: $0.frame, free: $0.visibleFrame) }
    }
    func stand() {
        guard hand == nil, let (s, p) = Perch.stand(on: home.screen, along: home.along, screens: Self.screens) else { return }
        if s != screen || p != at { screen = s; at = p; move() }
    }
    private func move() {
        guard let s = screen else { return }
        panel?.setFrame(CGRect(x: at.x - Self.foot.x, y: at.y - (Self.size.height - Self.foot.y), width: Self.size.width, height: Self.size.height), display: false)
        let k = Self.scale
        pile.room = .init(left: (s.frame.minX - at.x) / k, right: (s.frame.maxX - at.x) / k, top: -(s.frame.maxY - at.y) / k)
        layTouches()
    }

    // MARK: - Time

    /// Something happened, so it moves for a while.
    func stir() { stirred = now; bunny.isQuiet = false; guard isVisible else { return }; wake?.cancel(); wake = nil; run(at: max(rate, 30)) }
    private func rest() { timer?.cancel(); timer = nil; rate = 0; wake?.cancel(); wake = nil }
    private func run(at r: Double) {
        guard r != rate || timer == nil else { return }
        if timer == nil { last = now }
        timer?.cancel(); rate = r
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + 1 / r, repeating: 1 / r, leeway: .milliseconds(r < 10 ? 40 : 1))
        t.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.tick() } }
        t.resume(); timer = t
    }
    private func tick() {
        let time = now; var left = min(time - last, 0.25); last = time
        while left > 0 { let h = min(left, 1.0 / 30); bunny.step(h); pile.step(h, on: bunny); left -= h }
        if measuring == "busy", bunny.action == nil { bunny.play([.hop, .thump, .look, .boop].randomElement()!) }
        frame &+= 1; layTouches()
        if pile.isInTheAir { raiseAir() } else if air != nil, hand == nil { dropAir() }
        if !bunny.isQuiet, time - stirred > Self.breathes, hand == nil, measuring != "busy", measuring != "breathe" { bunny.isQuiet = true }
        let lively = max(bunny.picturesPerSecond, pile.speed > 90 ? 60 : pile.speed > 32 || pile.isWaiting ? 30 : 0)
        if lively > 10 { run(at: lively); return }
        if measuring == "breathe" || time - stirred < Self.breathes || hand != nil { run(at: Self.slow); return }
        sleepAWhile()
    }
    /// Quite still, and drawing nothing, until something happens or it feels like moving.
    private func sleepAWhile() {
        rest()
        guard measuring != "still", !bunny.calm else { return }
        let pause = Double.random(in: 30...60)
        wake = Task { [weak self] in
            try? await Task.sleep(for: .seconds(pause), tolerance: .seconds(5))
            guard !Task.isCancelled, let self, self.isVisible else { return }
            self.wake = nil; self.bunny.fidget(); self.last = self.now; self.stirred = self.now - Self.breathes + 0.5; self.run(at: 30)
        }
    }

    // MARK: - What it carries

    func carry(_ p: DesktopPile) {
        loads = Dictionary(p.apps.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let mood = Bunny.Mood(p.mood)
        if mood != bunny.mood { bunny.setMood(mood, joy: false) }
        pile.update(p.apps.map { ($0.id, $0.share, Pile.half($0.share), $0.isBusy) })
        if bunny.calm { for _ in 0..<480 { bunny.step(1.0 / 60); pile.step(1.0 / 60, on: bunny) } }
        stir()
    }
    func left(_ id: String) { if question?.id == id { closeNote(); question = nil }; pile.remove(id); stir() }

    private var side: Double { screen.map { at.x < $0.frame.midX ? 1 : -1 } ?? 1 }       // towards the far edge
    func closed(_ id: String) {
        asked = nil; closeNote()
        guard isShown else { bunny.relax(); return pile.forget(id) }      // nobody is looking
        switch pile.items.first(where: { $0.id == id })?.phase {
        case .stacked, .waiting: pile.kick(id, side: side); if bunny.calm { bunny.relax() } else { bunny.kick(side: side) }
        case .held, .aside: pile.sendOff(id); bunny.relax(); if !bunny.calm { bunny.poke() }
        case .flying, .leaving, nil: bunny.relax()
        }
        stir()
    }
    func stayed(_ id: String) { bunny.relax(); pile.putBack(id); stir() }

    // MARK: - Notes

    func ask(_ l: Load, keyboard: Bool = false) {
        guard isShown, question == nil, !bunny.isBraced, l.canBeKicked else { return }
        question = l
        put(AskBubble(load: l) { [weak self] in self?.answer($0) }, size: AskBubble.size, keyboard: keyboard, by: pile.items.first { $0.id == l.id })
        if !keyboard { Quitter.say("Kick out \(l.name)?") }
        stir()
    }
    private func answer(_ yes: Bool) {
        guard let l = question else { return }
        question = nil; closeNote()
        if yes {
            asked = l.id
            if pile.items.first(where: { $0.id == l.id })?.phase == .stacked { bunny.brace(side: side) }
            owner?.agreed(l)
        } else { pile.putBack(l.id); owner?.kept() }
        stir()
    }
    func say(_ s: String, for seconds: Double = 6) {
        guard isShown, question == nil else { return }
        let view = Text(s).font(.system(size: 13.5, weight: .semibold)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 15).padding(.vertical, 11).frame(width: 220, alignment: .leading).modifier(Paper()).onTapGesture { [weak self] in self?.closeNote() }
        put(view, size: nil, keyboard: false, by: nil)
        noteLeaves = Task { [weak self] in try? await Task.sleep(for: .seconds(seconds)); if !Task.isCancelled { self?.closeNote() } }
    }
    private func put(_ view: some View, size: CGSize?, keyboard: Bool, by it: Pile.Item?) {
        closeNote()
        guard let s = screen else { return }
        let host = FirstClick(rootView: view), p = QuietPanel.make(host), k = Self.scale
        let w = max(p.frame.width, size?.width ?? 0), h = p.frame.height
        let x = at.x + (it?.at.x ?? 0) * k, y = at.y - (it?.at.y ?? -170) * k, gap = max(it?.half ?? 0, abs(it?.at.x ?? 0) < 150 ? 185 : 0) * k + 16
        let right = x + gap, left = x - gap - w, area = s.free.insetBy(dx: 10, dy: 10)
        p.setFrame(CGRect(x: right + w < area.maxX ? right : max(area.minX, left), y: min(area.maxY - h, max(area.minY, y - h / 2)), width: w, height: h), display: true)
        p.mayType = keyboard
        note = p
        if keyboard { p.makeKeyAndOrderFront(nil) } else { p.orderFrontRegardless() }
    }
    private func closeNote() { noteLeaves?.cancel(); noteLeaves = nil; note?.orderOut(nil); note = nil }

    // MARK: - The air: a see-through window over the whole screen, only while something flies

    private func raiseAir() {
        guard let s = screen else { return }
        if air == nil { air = QuietPanel.make(NSHostingView(rootView: AirView(stage: self)), clicks: false) }
        if air?.frame != s.frame { air?.setFrame(s.frame, display: true) }
        if air?.isVisible == false { air?.orderFrontRegardless(); note?.orderFrontRegardless() }
    }
    private func dropAir() { air?.orderOut(nil); air = nil }

    // MARK: - Touch

    private func units(_ p: CGPoint) -> Point { Point((p.x - at.x) / Self.scale, -(p.y - at.y) / Self.scale) }
    private func thing(at p: CGPoint) -> Load? { pile.hit(units(p)).flatMap { loads[$0] } }

    /// Puts the touch windows over what is drawn. Never while something is in the hand: the window under the hand must stay.
    private func layTouches() {
        guard hand == nil else { return }
        let k = Self.scale, up = isShown
        func onScreen(_ r: CGRect) -> CGRect { CGRect(x: at.x + r.minX * k, y: at.y - r.maxY * k, width: r.width * k, height: r.height * k) }
        let boxes = up ? (bunny.touchable + pile.touchable.map(\.box)).map(onScreen) : []
        while touches.count < boxes.count { touches.append(TouchPanel(self, closes: false)); note?.orderFrontRegardless() }
        for (i, t) in touches.enumerated() { if i < boxes.count { t.put(boxes[i]) } else if t.panel.isVisible { t.panel.orderOut(nil) } }
        if up, isPointedAt {
            if closer == nil { closer = TouchPanel(self, closes: true) }
            let c = closeButton
            closer?.put(CGRect(x: at.x - Self.foot.x + c.x - 13, y: at.y + Self.foot.y - c.y - 13, width: 26, height: 26))
        } else if closer?.panel.isVisible == true { closer?.panel.orderOut(nil) }
    }
    /// The middle of the little × in the drawing.
    var closeButton: CGPoint { CGPoint(x: Self.foot.x + (slipsLeft ? 88 : -88), y: Self.foot.y - 92) }

    private var top: Double { pile.items.filter { $0.phase == .stacked }.map { $0.at.y - $0.half }.min() ?? -250 }
    /// The pointer came, moved or left. It may cross a gap on its way to the ×, so leaving is looked at again a moment later.
    func point() {
        pointer?.cancel(); pointer = nil
        let p = units(mouse()), near = abs(p.x) < 300 && p.y > top - 50 && p.y < 20
        let on = isShown && hand == nil && (pile.hit(p) != nil || bunny.touchable.contains { $0.contains(CGPoint(x: p.x, y: p.y)) } || (isPointedAt && near))
        if on != isPointedAt { isPointedAt = on; layTouches(); stir() }
        let gaze = on ? Point(min(1, max(-1, p.x / 230)), min(1, max(-1, (p.y + 130) / 230))) : nil
        if let gaze { if (((gaze - (bunny.gaze ?? .zero)) * (gaze - (bunny.gaze ?? .zero))).sum()) > 0.01 { bunny.gaze = gaze; stir() } }
        else if bunny.gaze != nil { bunny.gaze = nil; bunny.lookAhead(); stir() }
        if on { pointer = Task { [weak self] in try? await Task.sleep(for: .seconds(0.7)); if !Task.isCancelled { self?.point() } } }
    }
    func menu() -> NSMenu {
        let m = NSMenu()
        for (title, act) in [("Check My Mac", { [weak self] in self?.owner?.openLapDoc() }), ("Send the Bunny Away", { [weak self] in self?.owner?.leave() }),
                             ("Stop Watching My Mac", { [weak self] in Watching.shared.isOn = false; self?.owner?.leave() })] as [(String, () -> Void)] { m.addItem(MenuAct(title, act)) }
        return m
    }
    func press() {
        guard isShown else { return }
        let mouse = self.mouse()
        if hand == nil {
            guard question == nil, !bunny.isBraced else { return }
            from = mouse; moved = false; toss = Toss()
            if let l = thing(at: mouse), let it = pile.items.first(where: { $0.id == l.id }) { hand = .thing(l, it.at - units(mouse)) } else { hand = .bunny(at.x - mouse.x) }
            closeNote()
        }
        if abs(mouse.x - from.x) + abs(mouse.y - from.y) > 4 { moved = true }
        guard moved, let hand else { return }
        switch hand {
        case .thing(let l, let grip):
            toss.add(units(mouse), at: now); pile.hold(l.id, at: units(mouse) + grip); raiseAir()
        case .bunny(let grip):
            let all = Self.screens, s = all.first { $0.frame.insetBy(dx: -1, dy: -1).contains(mouse) } ?? screen
            guard let s else { return }
            let old = at.x
            home = (s.id, Perch.along(mouse.x + grip, on: s))
            if let (s, p) = Perch.stand(on: s.id, along: home.along, screens: all) { screen = s; at = p; move() }
            swing = min(150, max(-150, swing * 0.7 - (at.x - old) * 6))
            bunny.pull(Point(swing, -34))      // dangles behind the hand
        }
        stir()
    }
    func letGo() {
        guard let hand else { return }
        self.hand = nil
        switch hand {
        case .thing(let l, _):
            if !moved { ask(l) } else if pile.release(l.id, speed: toss.speed(at: now)) { ask(l) }
        case .bunny:
            if moved { bunny.letGo(); if let s = screen { owner?.remember(s.id, home.along) } }
            else { bunny.poke(); owner?.repeatIt() }
        }
        if isShown { stir() }
    }

    /// Plays `--try`.
    func play(_ act: String, _ l: Load) async {
        if act == "say" { owner?.repeatIt(); return }
        if act == "hand" { return await tryHand(l) }
        if act.hasPrefix("throw") {
            pile.hold(l.id, at: Point(side * 320, -560)); raiseAir(); stir()
            try? await Task.sleep(for: .seconds(0.45))
            if pile.release(l.id, speed: Point(side * 1500, -700)) { ask(l) }
        } else { ask(l, keyboard: act == "keys") }
        guard act != "ask", act != "keys" else { return }
        try? await Task.sleep(for: .seconds(2.5))
        answer(!act.hasSuffix("keep"))
    }
}

/// `--try hand` plays a person's mouse through the real touch windows: tap an app and keep it, throw it and keep it, carry the bunny, press the ×.
private extension DesktopStage {
    func tryHand(_ l: Load) async {
        let k = Self.scale
        func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        func spot(_ p: Point) -> CGPoint { CGPoint(x: at.x + p.x * k, y: at.y - p.y * k) }
        func app() -> CGPoint { spot(pile.items.first { $0.id == l.id }?.at ?? .zero) }
        func send(_ t: NSEvent.EventType, _ w: NSWindow) {
            let p = w.convertPoint(fromScreen: mouse())
            if let e = NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(e) }
        }
        func drag(_ path: [CGPoint], _ what: String) async {
            mouse = { path[0] }
            let all = touches.map(\.panel) + [closer?.panel].compactMap { $0 }
            guard let w = all.last(where: { $0.isVisible && $0.frame.contains(path[0]) }) else { return print("hand: nothing to touch for", what) }
            send(.leftMouseDown, w)
            for p in path.dropFirst() { await wait(0.02); mouse = { p }; send(.leftMouseDragged, w) }
            await wait(0.03); send(.leftMouseUp, w)
            print("hand:", what, "asks:", question?.name ?? "no", "phase:", pile.items.first { $0.id == l.id }.map { "\($0.phase)" } ?? "-", "bunny at", Int(at.x), "visiting:", owner?.isVisiting ?? false); fflush(stdout)
        }
        func line(_ a: CGPoint, _ b: CGPoint, _ n: Int) -> [CGPoint] { (0...n).map { i in let t = Double(i) / Double(n); return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) } }
        await drag([app()], "tap"); await wait(1.5); answer(false); await wait(2)
        let a = app(); await drag(line(a, CGPoint(x: a.x - 200, y: a.y + 220), 9), "throw"); await wait(1.5); answer(false); await wait(3)
        let b = spot(Point(0, -30)); await drag(line(b, CGPoint(x: b.x - 500, y: b.y + 40), 40), "carry"); await wait(2)
        mouse = { [at] in CGPoint(x: at.x, y: at.y + 12) }; point(); await wait(1)
        await drag([CGPoint(x: at.x - Self.foot.x + closeButton.x, y: at.y + Self.foot.y - closeButton.y)], "×"); await wait(0.3)
        print("hand: shown afterwards:", isShown); fflush(stdout)
        mouse = { NSEvent.mouseLocation }
    }
}

private struct DesktopView: View {
    @ObservedObject var stage: DesktopStage
    private var described: String {
        let on = stage.pile.items.compactMap { stage.loads[$0.id] }.map { "\($0.name), \($0.amount)" }
        return on.isEmpty ? "Nothing on its head" : "On its head: " + on.joined(separator: "; ")
    }
    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { c, _ in
                _ = stage.frame
                let k = DesktopStage.scale, jolt = PileDrawing.jolt(stage.pile, stage.bunny.t)
                c.translateBy(x: DesktopStage.foot.x + jolt.x * 0.5, y: DesktopStage.foot.y); c.scaleBy(x: k, y: k)
                BunnyDrawing(b: stage.bunny, pencil: stage.pencil, c: c, loaded: !stage.pile.isEmpty, shaded: false).draw()
                PileDrawing(pile: stage.pile, loads: stage.loads, pencil: stage.pencil, frame: stage.bunny.wobbleFrame, c: c, named: stage.isPointedAt,
                            shows: { $0.phase == .stacked || $0.phase == .leaving }, slips: (k, stage.slipsLeft), ceiling: -950).draw()
            }
            .accessibilityElement().accessibilityLabel("LapDoc's bunny").accessibilityValue(described).accessibilityAddTraits(.isImage)
            .accessibilityActions {
                ForEach(stage.loads.values.sorted { $0.share > $1.share }) { l in Button("Kick out \(l.name)…") { stage.ask(l, keyboard: true) } }
                Button("Send the bunny away") { stage.owner?.leave() }
            }
            if stage.isPointedAt {
                Image(systemName: "xmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Look.ink).frame(width: 24, height: 24)
                    .background(.white, in: Circle()).overlay(Circle().strokeBorder(BunnyDrawing.line, lineWidth: 2))
                    .accessibilityHidden(true)          // the bunny itself has the same action
                    .position(stage.closeButton)
            }
        }
        .frame(width: DesktopStage.size.width, height: DesktopStage.size.height)
        .environment(\.colorScheme, .light)
    }
}

private struct AirView: View {
    @ObservedObject var stage: DesktopStage
    var body: some View {
        Canvas { c, _ in
            _ = stage.frame
            guard let s = stage.screen else { return }
            let k = DesktopStage.scale, jolt = PileDrawing.jolt(stage.pile, stage.bunny.t)
            c.translateBy(x: stage.at.x - s.frame.minX + jolt.x, y: s.frame.maxY - stage.at.y + jolt.y); c.scaleBy(x: k, y: k)
            let d = PileDrawing(pile: stage.pile, loads: stage.loads, pencil: stage.pencil, frame: stage.bunny.wobbleFrame, c: c, named: false,
                                shows: { [.held, .aside, .flying].contains($0.phase) })
            d.draw(); d.cracks(px: 1 / k)
        }
        .ignoresSafeArea().accessibilityHidden(true)
    }
}

private final class MenuAct: NSMenuItem {
    private let act: () -> Void
    init(_ title: String, _ act: @escaping () -> Void) { self.act = act; super.init(title: title, action: #selector(go), keyEquivalent: ""); target = self }
    required init(coder: NSCoder) { fatalError() }
    @objc private func go() { act() }
}
