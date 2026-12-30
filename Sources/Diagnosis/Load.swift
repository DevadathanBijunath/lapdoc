import Foundation

/// Something weighing the Mac down, shown as an object on the bunny. Its area follows `share`, so it can't exaggerate.
public struct Load: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case app, program, disk }
    public var id: String
    public var name: String
    public var kind: Kind
    /// 0...1 of this Mac's memory or processor, whichever it takes more of. For the disk, how full it is.
    public var share: Double
    /// The reading behind the size, such as "3.2 GB".
    public var amount: String
    /// True when the processor, not memory, is what it takes most of.
    public var isBusy: Bool
    public var fix: Fix
}

extension Diagnoser {
    /// Everything big enough to matter that a person could do something about, biggest first. macOS's own parts are left out.
    static func loads(_ m: Measurements) -> [Load] {
        let memory = m.memory?.totalBytes ?? .infinity, cores = Double(max(m.cpu?.cores ?? 8, 1))
        return (m.apps ?? []).filter { $0.kind != .system && $0.kind != .indexing }.compactMap { app -> Load? in
            let held = app.memoryBytes / memory, work = app.coresUsed / cores, busy = work >= 0.15 && work > held
            guard held >= 0.03 || busy else { return nil }
            return Load(id: app.bundleID ?? "program:" + app.name, name: app.name, kind: app.bundleID == nil ? .program : .app,
                        share: min(1, busy ? work : held), amount: busy ? percent(work) + " of processor" : gib(app.memoryBytes), isBusy: busy,
                        fix: app.bundleID.map { quit(app.name, $0) }
                            ?? Fix(.openActivityMonitor, "Look at it in Activity Monitor", "\(app.name) has no window, so I can't ask it to quit. This opens Activity Monitor, where it is listed. Nothing is closed for you."))
        }
        .sorted { ($0.share, $1.id) > ($1.share, $0.id) }
    }
    /// The five biggest.
    static func pile(_ m: Measurements, disk: Finding?, diskLeads: Bool = false) -> [Load] {
        var out = Array(loads(m).prefix(5))
        if let disk, let d = m.disk, disk.weight >= Limit.problem {
            let full = Load(id: "disk", name: "Full disk", kind: .disk, share: 1 - d.freeBytes / d.totalBytes,
                                        amount: gb(d.freeBytes) + " free", isBusy: false, fix: disk.fix)
            out = diskLeads ? [full] + out.prefix(4) : out.prefix(4) + [full]
        }
        return out
    }
}
