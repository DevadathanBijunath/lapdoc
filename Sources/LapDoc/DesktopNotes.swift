import AppKit
import BunnyMotion
import Diagnosis
import SwiftUI

/// The paper notes next to the desktop bunny: its question, and what it says.
extension DesktopStage {
    func ask(_ load: Load, keyboard: Bool = false) {
        guard isShown, question == nil, !bunny.isBraced, load.canBeKicked else { return }
        question = load
        let bubble = AskBubble(load: load) { [weak self] in self?.answer($0) }
        put(bubble, size: AskBubble.size, keyboard: keyboard, by: pile.items.first { $0.id == load.id })
        if !keyboard { Quitter.say("Kick out \(load.name)?") }
        stir()
    }
    func answer(_ yes: Bool) {
        guard let load = question else { return }
        question = nil
        closeNote()
        if yes {
            asked = load.id
            if pile.items.first(where: { $0.id == load.id })?.phase == .stacked { bunny.brace(side: side) }
            owner?.agreed(load)
        } else {
            pile.putBack(load.id)
            owner?.kept()
        }
        stir()
    }
    /// A line of its own. A click closes it.
    func say(_ words: String, for seconds: Double = 6) {
        guard isShown, question == nil else { return }
        let view = Text(words)
            .font(.system(size: 13.5, weight: .semibold))
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 15)
            .padding(.vertical, 11)
            .frame(width: 220, alignment: .leading)
            .modifier(Paper())
            .onTapGesture { [weak self] in self?.closeNote() }
        put(view, size: nil, keyboard: false, by: nil)
        noteLeaves = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.closeNote() }
        }
    }

    /// Next to the item it is about, or next to the bunny's head. On the right if there is room.
    private func put(_ view: some View, size: CGSize?, keyboard: Bool, by item: Pile.Item?) {
        closeNote()
        guard let screen else { return }
        let panel = QuietPanel.make(FirstClick(rootView: view))
        let k = Self.scale
        let width = max(panel.frame.width, size?.width ?? 0)
        let height = panel.frame.height
        let about = item?.at ?? Point(0, -170)
        let x = at.x + about.x * k
        let y = at.y - about.y * k
        // Far enough from the item, and from the bunny when the item is above it.
        let gap = max(item?.half ?? 0, abs(about.x) < 150 ? 185 : 0) * k + 16
        let right = x + gap
        let left = x - gap - width
        let area = screen.free.insetBy(dx: 10, dy: 10)
        let place = CGRect(
            x: right + width < area.maxX ? right : max(area.minX, left),
            y: min(area.maxY - height, max(area.minY, y - height / 2)), width: width, height: height)
        panel.setFrame(place, display: true)
        panel.mayType = keyboard
        note = panel
        if keyboard { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }
    }
    func closeNote() {
        noteLeaves?.cancel()
        noteLeaves = nil
        note?.orderOut(nil)
        note = nil
    }
}
