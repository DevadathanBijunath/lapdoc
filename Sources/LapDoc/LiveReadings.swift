import Diagnosis
import Foundation
import SystemReader

/// What the Mac is doing during a check. Kept apart from `Model` so only the drawing updates.
@MainActor final class Live: ObservableObject {
    static let every = 0.2
    @Published private(set) var beats: [Pulse.Beat] = []
    @Published private(set) var disk: String?
    @Published private(set) var heat: String?
    private(set) var length = 6.0
    private(set) var last = Date()
    private var task: Task<Void, Never>?

    func start(length: Double, example: Measurements?) {
        beats = []
        disk = nil
        heat = nil
        self.length = length
        last = Date()
        task?.cancel()
        task = Task { [weak self] in
            let pulse = Pulse()
            for i in 1...Int(length / Self.every) {
                try? await Task.sleep(for: .seconds(Self.every))
                guard let self, !Task.isCancelled else { return }
                if let example {
                    beats.append(Self.beat(i, of: example))
                } else if let b = pulse.beat() {
                    beats.append(b)
                }
                last = Date()
                let done = Double(i) * Self.every / length
                if done > 0.3, disk == nil { disk = Self.say(example == nil ? Pulse.disk() : example?.disk) }
                if done > 0.55, heat == nil { heat = Self.say(example == nil ? Pulse.heat() : example?.heat) }
            }
        }
    }
    func stop() {
        task?.cancel()
        task = nil
    }

    /// Steady made-up readings with a natural wobble.
    private static func beat(_ i: Int, of m: Measurements) -> Pulse.Beat {
        let wobble = 1 + 0.25 * sin(Double(i) * 1.9) + 0.18 * sin(Double(i) * 0.83)
        return .init(
            busy: min(1, (m.cpu?.busy ?? 0) * wobble), swap: (m.memory?.swapBytesPerSecond ?? 0) * wobble)
    }

    private static func say(_ d: Measurements.Disk?) -> String {
        d.map { "\(Int(($0.freeBytes / 1e9).rounded())) GB of disk space free" } ?? "Couldn't read the disk"
    }
    private static func say(_ h: Measurements.Heat?) -> String {
        switch h {
        case .normal: "Not hot"
        case .warm: "A little warm"
        case .hot: "Hot"
        case .critical: "Very hot"
        case nil: "Couldn't read the heat"
        }
    }
}
