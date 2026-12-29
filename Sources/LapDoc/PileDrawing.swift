import AppKit
import BunnyMotion
import Diagnosis
import SwiftUI

/// App icons and labels, each drawn once and kept: laying out text for every picture would cost more than the bunny does.
@MainActor enum Icons {
    private static var kept: [String: Image] = [:], labels: [String: (Image, CGSize)] = [:]

    /// `whole` gives a long name more lines instead of shortening it.
    static func label(for l: Load, whole: Bool) -> (Image, CGSize)? {
        let key = l.name + "|" + l.amount + (whole ? "|" : "")
        if let i = labels[key] { return i }
        let long = l.name.count > 17, name = long && !whole ? l.name.prefix(16) + "…" : l.name
        let r = ImageRenderer(content: VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.system(size: 16.5, weight: .semibold)).frame(width: long && whole ? 152 : nil, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            Text(l.amount).font(.system(size: 15)).opacity(0.8)
        }.foregroundStyle(Look.ink).fixedSize())
        r.scale = 3
        guard let cg = r.cgImage else { return nil }
        let made = (Image(decorative: cg, scale: 3), CGSize(width: Double(cg.width) / 3, height: Double(cg.height) / 3))
        labels[key] = made
        return made
    }
    /// Name and size on a slip of paper, readable over any desktop. In points.
    static func slip(for l: Load) -> (Image, CGSize)? {
        let key = l.name + "|" + l.amount + "|slip"
        if let i = labels[key] { return i }
        // one line, so that the slips of two small apps never cover each other, and short enough for the window
        let most = l.amount.count > 8 ? 13 : 20
        let r = ImageRenderer(content: HStack(spacing: 6) {
            Text(l.name.count > most ? l.name.prefix(most - 1) + "…" : l.name).font(.system(size: 12, weight: .semibold))
            Text(l.amount).font(.system(size: 11)).opacity(0.84)
        }.fixedSize().padding(.horizontal, 9).padding(.vertical, 2).modifier(Paper()))
        r.scale = 2
        guard let cg = r.cgImage else { return nil }
        if labels.count > 80 { labels = [:] }        // the sizes change, so old ones would pile up
        let made = (Image(decorative: cg, scale: 2), CGSize(width: Double(cg.width) / 2, height: Double(cg.height) / 2))
        labels[key] = made
        return made
    }
    static func image(for l: Load) -> Image? {
        guard l.kind == .app else { return nil }
        if let i = kept[l.id] { return i }
        // Example readings use made-up ids; borrow the icon of the Mac's own app with that name.
        let places = ["/Applications/\(l.name).app", "/System/Applications/\(l.name).app"].map { URL(fileURLWithPath: $0) }
        let url = l.id.hasPrefix("example.") ? places.first { FileManager.default.fileExists(atPath: $0.path) } : NSWorkspace.shared.urlForApplication(withBundleIdentifier: l.id)
        guard let url else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.resolvingSymlinksInPath().path), side = 320
        guard let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        NSGraphicsContext.current?.imageInterpolation = .high
        NSColor.white.setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: side, height: side), xRadius: 73, yRadius: 73).addClip()
        NSRect(x: 0, y: 0, width: side, height: side).fill()
        // macOS icons keep a clear margin of about a tenth; crop to the artwork
        let grow = Double(side) * 0.122
        icon.draw(in: NSRect(x: -grow, y: -grow, width: Double(side) + grow * 2, height: Double(side) + grow * 2))
        NSGraphicsContext.restoreGraphicsState()
        guard let cg = c.makeImage() else { return nil }
        let image = Image(decorative: cg, scale: 1)
        kept[l.id] = image
        return image
    }
}

/// The things on the bunny, each like a sticker with a pencil line round it.
@MainActor struct PileDrawing {
    let pile: Pile, loads: [String: Load], pencil: Pencil, frame: Int, c: GraphicsContext
    var named = true, wholeNames = false
    /// Which things to draw; the desktop bunny draws what flies in a window of its own.
    var shows: (Pile.Item) -> Bool = { _ in true }
    /// Points per unit when the names go on paper slips, and whether those go on the left.
    var slips: (scale: Double, left: Bool)?
    /// Things above this height fade in.
    var ceiling: Double?

    func draw() {
        for (i, it) in pile.items.enumerated() where it.phase != .waiting && shows(it) {
            guard let l = loads[it.id] else { continue }
            var c = c
            c.opacity = it.alpha * (ceiling.map { min(1, max(0, (it.at.y - $0) / 120)) } ?? 1)
            if named, it.phase != .leaving { label(l, it, c, lift: i == 0 && it.phase == .stacked ? it.half * 0.3 : 0) }
            c.translateBy(x: it.at.x, y: it.at.y); c.rotate(by: .radians(it.angle))
            c.scaleBy(x: it.scale, y: it.scale)
            let h = it.half
            func path(_ r: Double) -> Path { Path(roundedRect: CGRect(x: -r, y: -r, width: r * 2, height: r * 2), cornerRadius: r * 0.46, style: .continuous) }
            c.fill(path(h).offsetBy(dx: 5, dy: 5), with: .color(BunnyDrawing.line.opacity(0.22)))
            if let icon = Icons.image(for: l) {
                c.draw(icon, in: CGRect(x: -h, y: -h, width: h * 2, height: h * 2))
            } else if l.kind == .disk { drive(h, c, path(h)) } else { box(h, c, path(h)) }
            ink(outline(h), 110 + i * 5, c, closed: true)
        }
    }

    /// Where something hit the edge: white scratches with a pencil line in them. `px` is one point in units.
    func cracks(px: Double) {
        for k in pile.cracks {
            var c = c; c.opacity = k.alpha
            var p = Path(); for r in k.rays { p.addLines(r.map { CGPoint(x: $0.x, y: $0.y) }) }
            for (w, color) in [(5.0, Color.white), (1.6, BunnyDrawing.line)] { c.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: w * px, lineCap: .round, lineJoin: .round)) }
        }
    }
    static func jolt(_ pile: Pile, _ t: Double) -> CGPoint {
        let s = pile.shake * pile.shake
        return s > 0 ? CGPoint(x: sin(t * 83) * 13 * s, y: cos(t * 71) * 11 * s) : .zero
    }

    private func outline(_ h: Double) -> [Point] {
        let k = h * 0.8, m = h * 0.985
        return smooth([[-k * 0.6, -m], [k * 0.6, -m], [k, -k * 1.1], [m, -k * 0.6], [m, k * 0.6], [k, k * 1.1], [k * 0.6, m], [-k * 0.6, m], [-k, k * 1.1], [-m, k * 0.6], [-m, -k * 0.6], [-k, -k * 1.1]], closed: true, 5)
    }
    private func ink(_ p: [Point], _ seed: Int, _ c: GraphicsContext, _ width: Double = Pencil.width, closed: Bool = false) {
        var out = Path()
        for s in pencil.strokes(p, seed: seed, width: width, closed: closed, frame: frame) { out.addLines(s.map { CGPoint(x: $0.x, y: $0.y) }); out.closeSubpath() }
        c.fill(out, with: .color(BunnyDrawing.line))
    }
    /// A program without an icon comes in a cardboard box.
    private func box(_ h: Double, _ c: GraphicsContext, _ p: Path) {
        c.fill(p, with: .color(BunnyDrawing.caramel))
        c.fill(Path(CGRect(x: -h * 0.16, y: -h, width: h * 0.32, height: h * 0.8)), with: .color(.white.opacity(0.75)))
        ink(smooth([[-h * 0.95, -h * 0.28], [0, -h * 0.24], [h * 0.95, -h * 0.29]], closed: false), 160, c, 2.6)
        ink(smooth([[-h * 0.6, h * 0.35], [-h * 0.42, h * 0.5], [-h * 0.6, h * 0.65]], closed: false), 161, c, 2.6)
        ink(smooth([[-h * 0.28, h * 0.66], [h * 0.1, h * 0.65]], closed: false), 162, c, 2.6)
    }
    /// A drawer so full that paper sticks out.
    private func drive(_ h: Double, _ c: GraphicsContext, _ p: Path) {
        c.fill(p, with: .color(BunnyDrawing.ice))
        for (x, t) in [(-0.45, -0.1), (0.02, 0.06), (0.42, 0.14)] {
            var q = c; q.translateBy(x: h * x, y: -h * 0.42); q.rotate(by: .radians(t))
            let r = CGRect(x: -h * 0.24, y: -h * 0.4, width: h * 0.48, height: h * 0.8)
            q.fill(Path(r), with: .color(.white))
            ink(smooth([[r.minX, r.maxY], [r.minX, r.minY]], closed: false), 171, q, 2.2)
            ink(smooth([[r.minX, r.minY], [r.maxX, r.minY]], closed: false), 172, q, 2.2)
            ink(smooth([[r.maxX, r.minY], [r.maxX, r.maxY]], closed: false), 173, q, 2.2)
        }
        var low = c; low.clip(to: p)
        low.fill(Path(CGRect(x: -h, y: -h * 0.05, width: h * 2, height: h * 1.1)), with: .color(BunnyDrawing.ice))
        ink(smooth([[-h * 0.97, -h * 0.05], [0, -h * 0.02], [h * 0.97, -h * 0.05]], closed: false), 174, c, 3)
        ink(smooth([[-h * 0.25, h * 0.42], [0, h * 0.5], [h * 0.25, h * 0.42]], closed: false), 175, c, 3)
    }

    private func label(_ l: Load, _ it: Pile.Item, _ c: GraphicsContext, lift: Double) {
        guard it.landed, it.phase == .stacked else { return }
        if let slips {
            guard let (image, size) = Icons.slip(for: l) else { return }
            let w = size.width / slips.scale, h = size.height / slips.scale, gap = it.half * 1.08 + 12
            return c.draw(image, in: CGRect(x: slips.left ? it.at.x - gap - w : it.at.x + gap, y: it.at.y - h / 2, width: w, height: h))
        }
        let x = it.at.x + it.half * 1.08 + 12
        guard let (image, size) = Icons.label(for: l, whole: wholeNames) else { return }
        c.draw(image, in: CGRect(x: x, y: it.at.y - size.height / 2 - lift, width: size.width, height: size.height))
    }
}
