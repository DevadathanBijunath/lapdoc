import BunnyMotion
import Diagnosis
import SwiftUI
import SystemReader

/// What the Mac is doing during a check. Kept apart from `Model` so only the drawing updates.
@MainActor final class Live: ObservableObject {
    static let every = 0.2
    @Published private(set) var beats: [Pulse.Beat] = []
    @Published private(set) var disk: String?
    @Published private(set) var heat: String?
    private(set) var length = 6.0, last = Date()
    private var task: Task<Void, Never>?

    func start(length: Double, example: Measurements?) {
        beats = []; disk = nil; heat = nil; self.length = length; last = Date()
        task?.cancel()
        task = Task { [weak self] in
            let pulse = Pulse()
            for i in 1...Int(length / Self.every) {
                try? await Task.sleep(for: .seconds(Self.every))
                guard let self, !Task.isCancelled else { return }
                if let m = example {        // steady made-up readings with a natural wobble
                    let w = 1 + 0.25 * sin(Double(i) * 1.9) + 0.18 * sin(Double(i) * 0.83)
                    beats.append(.init(busy: min(1, (m.cpu?.busy ?? 0) * w), swap: (m.memory?.swapBytesPerSecond ?? 0) * w))
                } else if let b = pulse.beat() { beats.append(b) }
                last = Date()
                let done = Double(i) * Self.every / length
                if done > 0.3, disk == nil { disk = Self.say(example == nil ? Pulse.disk() : example?.disk) }
                if done > 0.55, heat == nil { heat = Self.say(example == nil ? Pulse.heat() : example?.heat) }
            }
        }
    }
    func stop() { task?.cancel(); task = nil }

    private static func say(_ d: Measurements.Disk?) -> String { d.map { "\(Int(($0.freeBytes / 1e9).rounded())) GB of disk space free" } ?? "Couldn't read the disk" }
    private static func say(_ h: Measurements.Heat?) -> String {
        switch h { case .normal: "Not hot"; case .warm: "A little warm"; case .hot: "Hot"; case .critical: "Very hot"; case nil: "Couldn't read the heat" }
    }
}

struct LiveView: View {
    @ObservedObject var live: Live
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var pencil = Pencil()
    /// Room above a graph for the pencil to stick out.
    static let over = 44.0

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            Text("Looking around…").font(.system(size: 38, weight: .bold)).tracking(-0.8)
            line("Processor", live.beats.last.map { "\(Int(($0.busy * 100).rounded()))% busy" } ?? " ", seed: 200) { $0.busy }
            line("Moving between memory and disk", live.beats.last.map { "\(Int(($0.swap / 1e6).rounded())) MB a second" } ?? " ", seed: 230) { [top = max(20e6, live.beats.map(\.swap).max() ?? 0)] in $0.swap / top }
            HStack(spacing: 26) { fact(live.disk); fact(live.heat) }.frame(height: 22)
        }
        .foregroundStyle(Look.ink)
    }

    @ViewBuilder private func fact(_ s: String?) -> some View {
        if let s { Text(s).font(.system(size: 14, weight: .medium)).transition(.opacity) }
    }

    private func line(_ name: String, _ value: String, seed: Int, _ read: @escaping (Pulse.Beat) -> Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.system(size: 14, weight: .medium))
                Spacer()
                Text(value).font(.system(size: 14, weight: .semibold)).monospacedDigit()
            }
            TimelineView(.animation(minimumInterval: still ? 0.2 : 1.0 / 30)) { time in
                Canvas { c, s in
                    let clock = still ? 0 : time.date.timeIntervalSinceReferenceDate
                    Self.graph(c, s, pencil, seed, live.beats.map(read), of: live.length / Live.every, part: still ? 1 : time.date.timeIntervalSince(live.last) / Live.every, clock: clock)
                }
            }
            .frame(height: 78 + Self.over).padding(.top, -Self.over)
        }
        .accessibilityElement(children: .combine)
    }

    /// The pencil draws the readings as they come in, one reading behind so that it can move smoothly.
    static func graph(_ c: GraphicsContext, _ size: CGSize, _ pencil: Pencil, _ seed: Int, _ v: [Double], of total: Double, part: Double, clock: Double) {
        let low = size.height - 6, high = Self.over + 14, step = (size.width - 34) / total
        var base = Path(); base.move(to: CGPoint(x: 0, y: low + 4)); base.addLine(to: CGPoint(x: size.width, y: low + 4))
        c.stroke(base, with: .color(Look.ink.opacity(0.25)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 6]))
        guard v.count > 1 else { return }
        var p = v.enumerated().map { Point(Double($0) * step + 2, low - min(1, max(0, $1)) * (low - high)) }
        let part = min(1, max(0, part)), end = p.count - 1
        p[end] = p[end - 1] + (p[end] - p[end - 1]) * part
        let curve = smooth(p, closed: false, 5)
        var under = Path(); under.addLines(curve.map { CGPoint(x: $0.x + 4, y: $0.y + 3) })
        under.addLine(to: CGPoint(x: p[end].x + 4, y: low + 4)); under.addLine(to: CGPoint(x: 4, y: low + 4)); under.closeSubpath()
        c.fill(under, with: .color(.white.opacity(0.55)))
        guard curve.count > 2 else { return }
        for s in pencil.strokes(curve, seed: seed, width: 4, frame: Int(clock.truncatingRemainder(dividingBy: 1e6) * 7) % 4) {
            var out = Path(); out.addLines(s.map { CGPoint(x: $0.x, y: $0.y) }); out.closeSubpath()
            c.fill(out, with: .color(BunnyDrawing.line))
        }
        // the pencil itself
        var q = c
        q.translateBy(x: p[end].x, y: p[end].y); q.rotate(by: .radians(0.62 + sin(clock * 23) * 0.05))
        func shape(_ pts: [(Double, Double)], _ color: Color) { var a = Path(); a.addLines(pts.map { CGPoint(x: $0.0, y: $0.1) }); a.closeSubpath(); q.fill(a, with: .color(color)) }
        shape([(0, 0), (-5, -13), (5, -13)], .white)
        shape([(0, 0), (-2, -5), (2, -5)], BunnyDrawing.line)
        shape([(-5, -13), (5, -13), (5, -42), (-5, -42)], BunnyDrawing.caramel)
        shape([(-5, -42), (5, -42), (5, -49), (-5, -49)], BunnyDrawing.pink)
        q.stroke(Path { $0.addLines([CGPoint(x: 0, y: 0), CGPoint(x: -5, y: -13), CGPoint(x: -5, y: -49), CGPoint(x: 5, y: -49), CGPoint(x: 5, y: -13)]); $0.closeSubpath() }, with: .color(BunnyDrawing.line), style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
    }
}
