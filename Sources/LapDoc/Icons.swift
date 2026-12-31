import AppKit
import BunnyMotion
import Diagnosis
import SwiftUI

/// App icons and labels, each drawn once and kept: laying out text for every picture would cost more than the
/// bunny does.
@MainActor enum Icons {
    private static var kept: [String: Image] = [:]
    private static var labels: [String: (Image, CGSize)] = [:]

    /// `whole` gives a long name more lines instead of shortening it.
    static func label(for l: Load, whole: Bool) -> (Image, CGSize)? {
        let key = l.name + "|" + l.amount + (whole ? "|" : "")
        if let i = labels[key] { return i }
        let long = l.name.count > 17
        let name = long && !whole ? l.name.prefix(16) + "…" : l.name
        let r = ImageRenderer(
            content: VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.system(size: 16.5, weight: .semibold))
                    .frame(width: long && whole ? 152 : nil, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(l.amount).font(.system(size: 15)).opacity(0.8)
            }.foregroundStyle(Look.ink).fixedSize())
        r.scale = 3
        guard let cg = r.cgImage else { return nil }
        let made = (
            Image(decorative: cg, scale: 3),
            CGSize(width: Double(cg.width) / 3, height: Double(cg.height) / 3)
        )
        labels[key] = made
        return made
    }
    /// Name and size on a slip of paper, readable over any desktop. In points.
    static func slip(for l: Load) -> (Image, CGSize)? {
        let key = l.name + "|" + l.amount + "|slip"
        if let i = labels[key] { return i }
        // one line, so that the slips of two small apps never cover each other, and short enough for the
        // window
        let most = l.amount.count > 8 ? 13 : 20
        let r = ImageRenderer(
            content: HStack(spacing: 6) {
                Text(l.name.count > most ? l.name.prefix(most - 1) + "…" : l.name).font(
                    .system(size: 12, weight: .semibold))
                Text(l.amount).font(.system(size: 11)).opacity(0.84)
            }.fixedSize().padding(.horizontal, 9).padding(.vertical, 2).modifier(Paper()))
        r.scale = 2
        guard let cg = r.cgImage else { return nil }
        if labels.count > 80 { labels = [:] }  // the sizes change, so old ones would pile up
        let made = (
            Image(decorative: cg, scale: 2),
            CGSize(width: Double(cg.width) / 2, height: Double(cg.height) / 2)
        )
        labels[key] = made
        return made
    }
    static func image(for l: Load) -> Image? {
        guard l.kind == .app else { return nil }
        if let i = kept[l.id] { return i }
        guard let app = place(of: l) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: app.resolvingSymlinksInPath().path)
        guard let sticker = sticker(icon) else { return nil }
        let image = Image(decorative: sticker, scale: 1)
        kept[l.id] = image
        return image
    }
    private static func place(of l: Load) -> URL? {
        guard l.id.hasPrefix("example.") else {
            return NSWorkspace.shared.urlForApplication(withBundleIdentifier: l.id)
        }
        // Example readings use made-up ids; borrow the icon of the Mac's own app with that name.
        return ["/Applications/\(l.name).app", "/System/Applications/\(l.name).app"]
            .map { URL(fileURLWithPath: $0) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }
    /// The icon cut to a rounded square on white.
    private static func sticker(_ icon: NSImage) -> CGImage? {
        let side = 320
        guard
            let c = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let square = NSRect(x: 0, y: 0, width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        NSGraphicsContext.current?.imageInterpolation = .high
        NSColor.white.setFill()
        NSBezierPath(roundedRect: square, xRadius: 73, yRadius: 73).addClip()
        square.fill()
        // macOS icons keep a clear margin of about a tenth; crop to the artwork.
        let grow = Double(side) * 0.122
        icon.draw(in: square.insetBy(dx: -grow, dy: -grow))
        NSGraphicsContext.restoreGraphicsState()
        return c.makeImage()
    }
}
