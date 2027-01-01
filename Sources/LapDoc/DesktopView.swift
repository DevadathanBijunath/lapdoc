import BunnyMotion
import Diagnosis
import SwiftUI

/// Draws the desktop bunny, what it carries, and the little × when the pointer is on it.
struct DesktopView: View {
    @ObservedObject var stage: DesktopStage
    private var described: String {
        let on = stage.pile.items.compactMap { stage.loads[$0.id] }.map { "\($0.name), \($0.amount)" }
        return on.isEmpty ? "Nothing on its head" : "On its head: " + on.joined(separator: "; ")
    }
    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { c, _ in
                _ = stage.frame
                let k = DesktopStage.scale
                let jolt = PileDrawing.jolt(stage.pile, stage.bunny.t)
                c.translateBy(x: DesktopStage.foot.x + jolt.x * 0.5, y: DesktopStage.foot.y)
                c.scaleBy(x: k, y: k)
                BunnyDrawing(
                    b: stage.bunny, pencil: stage.pencil, c: c, loaded: !stage.pile.isEmpty, shaded: false
                ).draw()
                PileDrawing(
                    pile: stage.pile, loads: stage.loads, pencil: stage.pencil,
                    frame: stage.bunny.wobbleFrame, c: c, named: stage.isPointedAt,
                    shows: { $0.phase == .stacked || $0.phase == .leaving }, slips: (k, stage.slipsLeft),
                    ceiling: -950
                ).draw()
            }
            .accessibilityElement()
            .accessibilityLabel("LapDoc's bunny")
            .accessibilityValue(described)
            .accessibilityAddTraits(.isImage)
            .accessibilityActions {
                ForEach(stage.loads.values.sorted { $0.share > $1.share }) { l in
                    Button("Kick out \(l.name)…") { stage.ask(l, keyboard: true) }
                }
                Button("Send the bunny away") { stage.owner?.leave() }
            }
            if stage.isPointedAt {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(Look.ink)
                    .frame(width: 24, height: 24)
                    .background(.white, in: Circle()).overlay(
                        Circle().strokeBorder(BunnyDrawing.line, lineWidth: 2)
                    )
                    .accessibilityHidden(true)  // the bunny itself has the same action
                    .position(stage.closeButton)
            }
        }
        .frame(width: DesktopStage.size.width, height: DesktopStage.size.height)
        .environment(\.colorScheme, .light)
    }
}

/// What is held, thrown or kicked, drawn over the whole screen.
struct AirView: View {
    @ObservedObject var stage: DesktopStage
    var body: some View {
        Canvas { c, _ in
            _ = stage.frame
            guard let s = stage.screen else { return }
            let k = DesktopStage.scale
            let jolt = PileDrawing.jolt(stage.pile, stage.bunny.t)
            c.translateBy(x: stage.at.x - s.frame.minX + jolt.x, y: s.frame.maxY - stage.at.y + jolt.y)
            c.scaleBy(x: k, y: k)
            let d = PileDrawing(
                pile: stage.pile, loads: stage.loads, pencil: stage.pencil, frame: stage.bunny.wobbleFrame,
                c: c, named: false,
                shows: { [.held, .aside, .flying].contains($0.phase) })
            d.draw()
            d.cracks(px: 1 / k)
        }
        .ignoresSafeArea().accessibilityHidden(true)
    }
}
