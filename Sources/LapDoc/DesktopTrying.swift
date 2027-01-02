import AppKit
import BunnyMotion
import Diagnosis
import SwiftUI

/// Plays the desktop bunny without a person, for pictures and tests.
extension DesktopStage {
    /// Plays `--try`.
    func play(_ act: String, _ load: Load) async {
        if act == "say" {
            owner?.repeatIt()
            return
        }
        if act == "hand" { return await tryHand(load) }
        if act.hasPrefix("throw") {
            pile.hold(load.id, at: Point(side * 320, -560))
            raiseAir()
            stir()
            try? await Task.sleep(for: .seconds(0.45))
            if pile.release(load.id, speed: Point(side * 1500, -700)) { ask(load) }
        } else {
            ask(load, keyboard: act == "keys")
        }
        guard act != "ask", act != "keys" else { return }
        try? await Task.sleep(for: .seconds(2.5))
        answer(act.hasSuffix("keep") ? .keep : act == "force-now" ? .force : .quit)
        guard act == "force", case .quitApp(let id, let name) = load.fix.action else { return }
        try? await Task.sleep(for: .seconds(Leaving.patience + 3))
        askForce(name) { [weak self] in self?.owner?.force(id, name) }
        try? await Task.sleep(for: .seconds(3))
        closeNote()
        owner?.force(id, name)
    }

    /// `--try hand` plays a person's mouse through the real touch windows: tap an app and keep it,
    /// throw it and keep it, carry the bunny, press the ×.
    private func tryHand(_ load: Load) async {
        let k = Self.scale
        func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        func spot(_ p: Point) -> CGPoint { CGPoint(x: at.x + p.x * k, y: at.y - p.y * k) }
        func app() -> CGPoint { spot(pile.items.first { $0.id == load.id }?.at ?? .zero) }
        func send(_ t: NSEvent.EventType, _ w: NSWindow) {
            let p = w.convertPoint(fromScreen: mouse())
            if let e = NSEvent.mouseEvent(
                with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            {
                w.sendEvent(e)
            }
        }
        func drag(_ path: [CGPoint], _ what: String) async {
            mouse = { path[0] }
            let all = touches.map(\.panel) + [closer?.panel].compactMap { $0 }
            guard let w = all.last(where: { $0.isVisible && $0.frame.contains(path[0]) }) else {
                return print("hand: nothing to touch for", what)
            }
            send(.leftMouseDown, w)
            for p in path.dropFirst() {
                await wait(0.02)
                mouse = { p }
                send(.leftMouseDragged, w)
            }
            await wait(0.03)
            send(.leftMouseUp, w)
            print(
                "hand:", what, "asks:", question?.name ?? "no", "phase:",
                pile.items.first { $0.id == load.id }.map { "\($0.phase)" } ?? "-", "bunny at", Int(at.x),
                "visiting:", owner?.isVisiting ?? false)
            fflush(stdout)
        }
        func line(_ a: CGPoint, _ b: CGPoint, _ n: Int) -> [CGPoint] {
            (0...n).map { i in
                let t = Double(i) / Double(n)
                return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            }
        }
        await drag([app()], "tap")
        await wait(1.5)
        answer(.keep)
        await wait(2)
        let a = app()
        await drag(line(a, CGPoint(x: a.x - 200, y: a.y + 220), 9), "throw")
        await wait(1.5)
        answer(.keep)
        await wait(3)
        let b = spot(Point(0, -30))
        await drag(line(b, CGPoint(x: b.x - 500, y: b.y + 40), 40), "carry")
        await wait(2)
        mouse = { [at] in CGPoint(x: at.x, y: at.y + 12) }
        point()
        await wait(1)
        await drag(
            [CGPoint(x: at.x - Self.foot.x + closeButton.x, y: at.y + Self.foot.y - closeButton.y)], "×")
        await wait(0.3)
        print("hand: shown afterwards:", isShown)
        fflush(stdout)
        mouse = { NSEvent.mouseLocation }
    }
}
