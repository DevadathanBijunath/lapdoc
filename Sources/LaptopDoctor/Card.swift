import AppKit
import Diagnosis
import SwiftUI
import UniformTypeIdentifiers

/// The picture people share. No computer name, user name or serial number.
struct Card: View {
    static let size = CGSize(width: 1200, height: 675)
    let diagnosis: Diagnosis
    let machine: String?
    var isExample = false

    var body: some View {
        let pet: CGFloat = 500
        ZStack(alignment: .topLeading) {
            Backdrop(lightAt: .init(x: 0.22, y: 0.5), reach: 700)
            Pet(mood: diagnosis.mood).frame(width: pet, height: pet).offset(x: 16, y: 80)
            VStack(alignment: .leading, spacing: 0) {
                Text(isExample ? "Example readings" : "Why is my Mac slow?").font(.system(size: 24, weight: .medium)).foregroundStyle(Look.accent)
                Spacer(minLength: 20)
                Text(diagnosis.headline).font(.system(size: 60, weight: .semibold)).tracking(-1.2).lineLimit(4).minimumScaleFactor(0.6)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach((diagnosis.lead?.evidence ?? [healthyLine]).prefix(2), id: \.self) { Text($0).lineLimit(3) }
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

    var body: some View {
        let card = Card(diagnosis: diagnosis, machine: machine, isExample: isExample)
        VStack(alignment: .leading, spacing: 16) {
            if let image = card.image() {
                Image(nsImage: image).resizable().frame(width: 640, height: 360).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityLabel("Result card: \(diagnosis.headline)")
            }
            HStack {
                Text(failed ?? "It may name an app you have open. Nothing else about you is in it.").font(.system(size: 12)).foregroundStyle(failed == nil ? Look.faint : Look.accent)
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
