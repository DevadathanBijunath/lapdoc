import Foundation

/// A few cheap readings, taken now and then while watching in the background.
public struct Glance: Equatable, Sendable {
    public var pressure: Measurements.Memory.Pressure?
    /// Averaged since the last glance.
    public var busy: Double?
    public var swapBytesPerSecond: Double?
    public var freeBytes: Double?
    public var heat: Measurements.Heat?
    public init(
        pressure: Measurements.Memory.Pressure? = nil, busy: Double? = nil, swapBytesPerSecond: Double? = nil,
        freeBytes: Double? = nil, heat: Measurements.Heat? = nil
    ) {
        self.pressure = pressure
        self.busy = busy
        self.swapBytesPerSecond = swapBytesPerSecond
        self.freeBytes = freeBytes
        self.heat = heat
    }
    /// Worth a closer look if it lasts. It is not an answer yet.
    var looksSlow: Bool {
        (pressure ?? .normal) != .normal
            || (busy ?? 0) >= Diagnoser.Limit.cpuBusy
            || (swapBytesPerSecond ?? 0) >= Diagnoser.Limit.swapSome
            || (freeBytes ?? .infinity) < Diagnoser.Limit.diskTiny
            || heat == .hot || heat == .critical
    }
}

/// Decides when a full check is worth its cost, and when a person is worth interrupting.
/// All times are in seconds.
public struct Watcher: Sendable {
    public static let every = 30.0
    /// It has to stay slow this long, so a short burst is ignored.
    static let patience = 3 * 60.0
    /// After a check that found nothing worth saying.
    static let restAfterLook = 10 * 60.0
    static let restAfterTelling = 60 * 60.0
    /// Before saying the same thing again, such as a full disk.
    static let sameAgain = 6 * 60 * 60.0

    private let patience: Double
    private var slowSince: Double?
    private var restUntil = -Double.infinity
    private var told: [Cause: Double] = [:]
    public init(patience: Double? = nil) { self.patience = patience ?? Self.patience }

    /// How long it has looked slow without a break.
    public func slowFor(at now: Double) -> Double { slowSince.map { now - $0 } ?? 0 }

    /// True when it is time for one full check. `now` is in seconds, from any fixed start.
    public mutating func see(_ glance: Glance, at now: Double) -> Bool {
        slowSince = glance.looksSlow ? slowSince ?? now : nil
        guard slowSince != nil, slowFor(at: now) >= patience, now >= restUntil else { return false }
        restUntil = now + Self.restAfterLook
        return true
    }

    /// True when the answer is clear and useful enough to interrupt someone.
    public mutating func shouldTell(_ d: Diagnosis, at now: Double) -> Bool {
        guard d.isUrgent, let lead = d.lead,
            now - (told[lead.cause] ?? -.infinity) >= Self.sameAgain
        else { return false }
        told[lead.cause] = now
        restUntil = now + Self.restAfterTelling
        return true
    }
}
