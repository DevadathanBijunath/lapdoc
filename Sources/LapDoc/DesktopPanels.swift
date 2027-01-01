import AppKit
import SwiftUI

/// The small windows the desktop bunny is made of.

/// Never takes the keyboard, unless the question was asked from the menu.
final class QuietPanel: NSPanel {
    var mayType = false
    override var canBecomeKey: Bool { mayType }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
    static func make(_ view: NSView, clicks: Bool = true) -> QuietPanel {
        let p = QuietPanel(
            contentRect: CGRect(origin: .zero, size: view.fittingSize),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.contentView = view
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .floating
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        // Not .fullScreenAuxiliary: it stays out of full-screen apps.
        p.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .stationary]
        p.animationBehavior = .none
        if !clicks { p.ignoresMouseEvents = true }
        return p
    }
}
/// Buttons work on the first click, without bringing LapDoc forward.
final class FirstClick<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// An empty window over one part of the bunny or the pile. The drawing itself ignores the mouse: macOS only
/// guesses which parts of a drawing are see-through, and gets it wrong when the drawing changes.
final class TouchPanel {
    let panel: QuietPanel
    init(_ stage: DesktopStage, closes: Bool) {
        let v = TouchView(stage, closes: closes)
        panel = QuietPanel.make(v)
        panel.ignoresMouseEvents = false  // said out loud, or an empty window lets clicks through
        panel.setAccessibilityElement(false)
        if closes { v.toolTip = "Hide the bunny. It comes back only when something is urgent again." }
    }
    func put(_ r: CGRect) {
        let f = panel.frame
        let moved = [f.minX - r.minX, f.minY - r.minY, f.width - r.width, f.height - r.height]
        if moved.contains(where: { abs($0) > 1.5 }) { panel.setFrame(r, display: false) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }
}

/// Passes the mouse on to the stage. The one over the × only closes.
final class TouchView: NSView {
    private weak var stage: DesktopStage?
    private let closes: Bool
    init(_ stage: DesktopStage, closes: Bool) {
        self.stage = stage
        self.closes = closes
        super.init(frame: CGRect(x: 0, y: 0, width: 20, height: 20))
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited],
                owner: self))
    }
    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func isAccessibilityElement() -> Bool { false }
    override func mouseMoved(with e: NSEvent) { stage?.point() }
    override func mouseEntered(with e: NSEvent) { stage?.point() }
    override func mouseExited(with e: NSEvent) { stage?.point() }
    override func mouseDown(with e: NSEvent) {
        if e.modifierFlags.contains(.control) { rightMouseDown(with: e) } else if !closes { stage?.press() }
    }
    override func mouseDragged(with e: NSEvent) { if !closes { stage?.press() } }
    override func mouseUp(with e: NSEvent) {
        if !closes {
            stage?.letGo()
        } else if bounds.contains(convert(e.locationInWindow, from: nil)) {
            stage?.owner?.leave()
        }
    }
    override func rightMouseDown(with e: NSEvent) {
        if let m = stage?.menu() { NSMenu.popUpContextMenu(m, with: e, for: self) }
    }
}

/// A menu item that runs a piece of code.
final class MenuAct: NSMenuItem {
    private let act: () -> Void
    init(_ title: String, _ act: @escaping () -> Void) {
        self.act = act
        super.init(title: title, action: #selector(go), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func go() { act() }
}
