import Foundation

/// Something weighing the Mac down, shown as an object on the bunny.
/// Its area follows `share`, so it can't exaggerate.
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

    /// Only an ordinary open app that can be asked to quit.
    /// Never a part of macOS, a program without a window, or the disk.
    public var canBeKicked: Bool {
        guard kind == .app, case .quitApp(let id, _) = fix.action else { return false }
        return !Self.isPartOfMacOS(id)
    }
    public static func isPartOfMacOS(_ id: String) -> Bool { partsOfMacOS.contains(id) }
    private static let partsOfMacOS: Set<String> = [
        "com.apple.finder", "com.apple.dock", "com.apple.loginwindow", "com.apple.systemuiserver",
        "com.apple.controlcenter", "com.apple.notificationcenterui", "com.apple.WindowManager",
    ]
}

extension Diagnoser {
    /// Everything big enough to matter that a person could do something about, biggest first.
    /// macOS's own parts are left out.
    static func loads(_ m: Measurements) -> [Load] {
        let totalMemory = m.memory?.totalBytes ?? .infinity
        let cores = Double(max(m.cpu?.cores ?? 8, 1))
        return (m.apps ?? [])
            .filter { $0.kind != .system && $0.kind != .indexing }
            .compactMap { load($0, totalMemory: totalMemory, cores: cores) }
            .sorted { ($0.share, $1.id) > ($1.share, $0.id) }
    }

    private static func load(
        _ app: Measurements.AppUsage, totalMemory: Double, cores: Double
    ) -> Load? {
        let memoryShare = app.memoryBytes / totalMemory
        let processorShare = app.coresUsed / cores
        let isBusy = processorShare >= 0.15 && processorShare > memoryShare
        guard memoryShare >= 0.03 || isBusy else { return nil }
        let look = Fix(
            .openActivityMonitor, "Look at it in Activity Monitor",
            "\(app.name) has no window, so I can't ask it to quit. "
                + "This opens Activity Monitor, where it is listed. Nothing is closed for you.")
        return Load(
            id: app.bundleID ?? "program:" + app.name,
            name: app.name,
            kind: app.bundleID == nil ? .program : .app,
            share: min(1, isBusy ? processorShare : memoryShare),
            amount: isBusy ? percent(processorShare) + " of processor" : gib(app.memoryBytes),
            isBusy: isBusy,
            fix: app.bundleID.map { quit(app.name, $0) } ?? look)
    }

    /// What goes on the bunny: five things at most. A full disk is one of them, first when it is the answer.
    static func pile(_ m: Measurements, disk: Finding?, diskLeads: Bool = false) -> [Load] {
        let apps = loads(m)
        guard let disk, disk.isProblem, let space = m.disk else { return Array(apps.prefix(5)) }
        let full = Load(
            id: "disk", name: "Full disk", kind: .disk,
            share: 1 - space.freeBytes / space.totalBytes,
            amount: gb(space.freeBytes) + " free",
            isBusy: false, fix: disk.fix)
        return diskLeads ? [full] + apps.prefix(4) : apps.prefix(4) + [full]
    }
}
