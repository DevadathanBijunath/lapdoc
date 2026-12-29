import AppKit
import BunnyMotion
import Diagnosis
import SwiftUI
import UniformTypeIdentifiers

/// The picture people share. No computer name, user name or serial number.
struct Card: View {
    static let size = CGSize(width: 1200, height: 675)
    let diagnosis: Diagnosis
    let machine: String?
    var isExample = false
    /// Off leaves out which apps are open.
    var showApps = true

    var body: some View {
        ZStack(alignment: .topLeading) {
            SceneryView(scenery: Scenery(diagnosis))
            Canvas { c, _ in
                let bunny = Bunny(mood: .init(diagnosis.mood), rand: { 0.6 }), pile = Pile(), pencil = Pencil(), things = showApps ? diagnosis.pile : diagnosis.pile.filter { $0.kind == .disk }
                pile.drop(things.map { ($0.id, $0.share, BunnyKeeper.half($0, of: diagnosis), false) }, after: 0)
                for i in 0..<300 { if i % 60 == 0 { bunny.stayStill() }; bunny.step(1.0 / 60); pile.step(1.0 / 60, on: bunny) }
                var c = c
                let k = things.isEmpty ? 1.15 : 0.92
                c.translateBy(x: 238, y: 604); c.scaleBy(x: k, y: k)
                BunnyDrawing(b: bunny, pencil: pencil, c: c, loaded: !pile.isEmpty).draw()
                PileDrawing(pile: pile, loads: Dictionary(things.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), pencil: pencil, frame: 0, c: c).draw()
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(isExample ? "Example readings" : "Why is my Mac slow?").font(.system(size: 24, weight: .medium)).foregroundStyle(Look.soft)
                Spacer(minLength: 20)
                Text(headline).font(.system(size: 66, weight: .bold)).tracking(-2).lineLimit(4).minimumScaleFactor(0.6)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(evidence.prefix(2), id: \.self) { Text($0).lineLimit(3) }
                }
                .font(.system(size: 25)).lineSpacing(5).foregroundStyle(Look.soft).padding(.top, 22)
                Spacer(minLength: 20)
                HStack {
                    Text("Laptop Doctor").fontWeight(.semibold)
                    Spacer()
                    if let machine { Text(machine).foregroundStyle(Look.soft) }
                }
                .font(.system(size: 21))
            }
            .foregroundStyle(Look.ink).frame(width: 600, height: 675 - 112, alignment: .leading).offset(x: 540, y: 56)
        }
        .frame(width: 1200, height: 675).clipped()
        .environment(\.colorScheme, .light)
    }
    private var headline: String { showApps ? diagnosis.headline : diagnosis.pile.filter { $0.kind != .disk }.reduce(diagnosis.headline) { $0.replacingOccurrences(of: $1.name, with: "One app") } }
    private var evidence: [String] {
        let all = diagnosis.lead?.evidence ?? [healthyLine]
        return showApps ? all : all.filter { line in !diagnosis.pile.contains { $0.kind != .disk && line.contains($0.name) } }
    }
    private var healthyLine: String {
        diagnosis.verdict == .healthy ? "Checked and fine: " + diagnosis.checkedAndFine.map { $0.lowercased() }.joined(separator: ", ") + "." : "There wasn't enough to go on for an honest answer."
    }

    @MainActor func image() -> NSImage? {
        let r = ImageRenderer(content: self); r.scale = 2
        return r.nsImage
    }
    @MainActor func png() -> Data? {
        let r = ImageRenderer(content: self); r.scale = 2
        return r.cgImage.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }
}

struct CardSheet: View {
    @Environment(\.dismiss) private var dismiss
    let diagnosis: Diagnosis
    let machine: String?
    let isExample: Bool
    @State private var failed: String?
    @State private var showApps = true

    var body: some View {
        let card = Card(diagnosis: diagnosis, machine: machine, isExample: isExample, showApps: showApps)
        VStack(alignment: .leading, spacing: 16) {
            if let image = card.image() {
                Image(nsImage: image).resizable().frame(width: 640, height: 360).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityLabel("Result card: \(diagnosis.headline)")
            }
            HStack {
                if let failed { Text(failed).font(.system(size: 12)) }
                else { Toggle("Show which apps are open", isOn: $showApps).font(.system(size: 13)) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save…") { save(card) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 680)
    }

    private func save(_ card: Card) {
        guard let png = card.png() else { failed = "The picture could not be made."; return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]; panel.nameFieldStringValue = "Laptop check.png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try png.write(to: url); dismiss() } catch { failed = "The picture could not be saved there." }
    }
}
