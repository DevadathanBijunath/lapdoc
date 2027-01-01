import AppKit
import BunnyMotion
import Diagnosis
import SwiftUI

/// What the mouse does to the desktop bunny: pointing, clicking, dragging and throwing.
extension DesktopStage {
    // MARK: - The air

    /// A see-through window over the whole screen, only while something flies.
    func raiseAir() {
        guard let s = screen else { return }
        if air == nil { air = QuietPanel.make(NSHostingView(rootView: AirView(stage: self)), clicks: false) }
        if air?.frame != s.frame { air?.setFrame(s.frame, display: true) }
        if air?.isVisible == false {
            air?.orderFrontRegardless()
            note?.orderFrontRegardless()
        }
    }
    func dropAir() {
        air?.orderOut(nil)
        air = nil
    }

    // MARK: - Touch

    /// A point of the screen in the bunny's own units.
    private func units(_ p: CGPoint) -> Point { Point((p.x - at.x) / Self.scale, -(p.y - at.y) / Self.scale) }
    private func thing(at p: CGPoint) -> Load? { pile.hit(units(p)).flatMap { loads[$0] } }

    /// Puts the touch windows over what is drawn. Never while something is in the hand: the window under the
    /// hand must stay.
    func layTouches() {
        guard hand == nil else { return }
        let k = Self.scale
        let boxes = isShown ? bunny.touchable + pile.touchable.map(\.box) : []
        while touches.count < boxes.count {
            touches.append(TouchPanel(self, closes: false))
            note?.orderFrontRegardless()
        }
        for (i, touch) in touches.enumerated() {
            if i < boxes.count {
                let box = boxes[i]
                touch.put(
                    CGRect(
                        x: at.x + box.minX * k, y: at.y - box.maxY * k,
                        width: box.width * k, height: box.height * k))
            } else if touch.panel.isVisible {
                touch.panel.orderOut(nil)
            }
        }
        if isShown, isPointedAt {
            if closer == nil { closer = TouchPanel(self, closes: true) }
            let x = at.x - Self.foot.x + closeButton.x
            let y = at.y + Self.foot.y - closeButton.y
            closer?.put(CGRect(x: x - 13, y: y - 13, width: 26, height: 26))
        } else if closer?.panel.isVisible == true {
            closer?.panel.orderOut(nil)
        }
    }
    /// The middle of the little × in the drawing.
    var closeButton: CGPoint { CGPoint(x: Self.foot.x + (slipsLeft ? 88 : -88), y: Self.foot.y - 92) }

    /// The top of what it carries.
    private var top: Double {
        pile.items.filter { $0.phase == .stacked }.map { $0.at.y - $0.half }.min() ?? -250
    }

    // MARK: - The pointer

    /// The pointer came, moved or left. It may cross a gap on its way to the ×, so leaving is looked at
    /// again a moment later.
    func point() {
        pointer?.cancel()
        pointer = nil
        let p = units(mouse())
        let isOver = isShown && hand == nil && (isOnBunny(p) || (isPointedAt && isNear(p)))
        if isOver != isPointedAt {
            isPointedAt = isOver
            layTouches()
            stir()
        }
        look(at: isOver ? p : nil)
        if isOver {
            pointer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(0.7))
                if !Task.isCancelled { self?.point() }
            }
        }
    }
    private func isOnBunny(_ p: Point) -> Bool {
        pile.hit(p) != nil || bunny.touchable.contains { $0.contains(CGPoint(x: p.x, y: p.y)) }
    }
    private func isNear(_ p: Point) -> Bool { abs(p.x) < 300 && p.y > top - 50 && p.y < 20 }

    private func look(at p: Point?) {
        if let p {
            let gaze = Point(min(1, max(-1, p.x / 230)), min(1, max(-1, (p.y + 130) / 230)))
            let change = gaze - (bunny.gaze ?? .zero)
            guard (change * change).sum() > 0.01 else { return }
            bunny.gaze = gaze
        } else {
            guard bunny.gaze != nil else { return }
            bunny.gaze = nil
            bunny.lookAhead()
        }
        stir()
    }

    func menu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(MenuAct("Check My Mac") { [weak self] in self?.owner?.openLapDoc() })
        menu.addItem(MenuAct("Send the Bunny Away") { [weak self] in self?.owner?.leave() })
        menu.addItem(
            MenuAct("Stop Watching My Mac") { [weak self] in
                Watching.shared.isOn = false
                self?.owner?.leave()
            })
        return menu
    }

    // MARK: - Pressing and dragging

    /// The button went down, or the pointer moved while it is down.
    func press() {
        guard isShown else { return }
        let mouse = self.mouse()
        if hand == nil {
            guard question == nil, !bunny.isBraced else { return }
            grab(at: mouse)
        }
        if abs(mouse.x - handStart.x) + abs(mouse.y - handStart.y) > 4 { moved = true }
        guard moved, let hand else { return }
        switch hand {
        case .thing(let load, let grip):
            toss.add(units(mouse), at: now)
            pile.hold(load.id, at: units(mouse) + grip)
            raiseAir()
        case .bunny(let grip):
            guard carry(to: mouse, grip) else { return }
        }
        stir()
    }

    private func grab(at mouse: CGPoint) {
        handStart = mouse
        moved = false
        toss = Toss()
        if let load = thing(at: mouse), let item = pile.items.first(where: { $0.id == load.id }) {
            hand = .thing(load, item.at - units(mouse))
        } else {
            hand = .bunny(at.x - mouse.x)
        }
        closeNote()
    }

    /// Carries the bunny along the bottom of whichever screen the pointer is on.
    private func carry(to mouse: CGPoint, _ grip: CGFloat) -> Bool {
        let screens = Self.screens
        let under = screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(mouse) } ?? screen
        guard let under else { return false }
        let old = at.x
        home = (under.id, Perch.along(mouse.x + grip, on: under))
        if let place = Perch.stand(on: under.id, along: home.along, screens: screens) {
            screen = place.screen
            at = place.foot
            move()
        }
        swing = min(150, max(-150, swing * 0.7 - (at.x - old) * 6))
        bunny.pull(Point(swing, -34))  // dangles behind the hand
        return true
    }

    /// The button came up. A click asks about an app, or makes the bunny say its line again.
    func letGo() {
        guard let hand else { return }
        self.hand = nil
        switch hand {
        case .thing(let load, _):
            if !moved || pile.release(load.id, speed: toss.speed(at: now)) { ask(load) }
        case .bunny:
            if moved {
                bunny.letGo()
                if let s = screen { owner?.remember(s.id, home.along) }
            } else {
                bunny.poke()
                owner?.repeatIt()
            }
        }
        if isShown { stir() }
    }
}
