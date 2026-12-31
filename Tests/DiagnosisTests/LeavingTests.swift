import Foundation
@testable import Diagnosis

enum LeavingTests {
    static let all: [(String, () -> Void)] = [
        ("kickNeedsAClosedApp", kickNeedsAClosedApp), ("refusalIsSaidOnce", refusalIsSaidOnce),
        ("savingLateStillCounts", savingLateStillCounts),
        ("macOSIsNeverKickable", macOSIsNeverKickable),
        ("desktopBlamesOnlyWhenTrue", desktopBlamesOnlyWhenTrue),
    ]
    static let gib = 1_073_741_824.0

    static func kickNeedsAClosedApp() {
        var l = Leaving(id: "a", name: "A", at: 100)
        // Still waiting, so no news and no kick.
        for t in stride(from: 100.0, to: 107.9, by: 0.25) { expect(l.see(isOpen: true, at: t) == nil) }
        expect(l.see(isOpen: false, at: 107.9) == .closed && l.isOver)
        expect(l.see(isOpen: false, at: 108) == nil)  // one kick only
    }
    static func refusalIsSaidOnce() {
        var l = Leaving(id: "a", name: "A", at: 0)
        var news: [Leaving.News] = []
        for t in stride(from: 0.0, through: 400, by: 0.25) {
            if let n = l.see(isOpen: true, at: t) { news.append(n) }
        }
        expect(news == [.stillOpen] && l.isOver)
        var m = Leaving(id: "a", name: "A", at: 0)
        // MacOS would not ask it: say so at once.
        expect(m.see(isOpen: true, wasAsked: false, at: 0) == .stillOpen && m.isOver)
    }
    static func savingLateStillCounts() {
        var l = Leaving(id: "a", name: "A", at: 0)
        expect(l.see(isOpen: true, at: 9) == .stillOpen && !l.isOver)
        expect(l.see(isOpen: false, at: 60) == .closed)  // saved a minute later, and really closed
    }
    static func macOSIsNeverKickable() {
        let apps: [Measurements.AppUsage] =
            [
                .init(name: "WindowServer", kind: .system, coresUsed: 7, memoryBytes: 4 * gib),
                .init(name: "Finder", kind: .app, bundleID: "com.apple.finder", memoryBytes: 3 * gib),
                .init(name: "mds", kind: .indexing, coresUsed: 4, memoryBytes: 2 * gib),
                .init(name: "helper", kind: .tool, memoryBytes: 2 * gib),
                .init(name: "Small", bundleID: "s", memoryBytes: 0.1 * gib),
                .init(name: "Big", bundleID: "b", memoryBytes: 2 * gib),
            ] + (1...6).map { .init(name: "A\($0)", bundleID: "a\($0)", memoryBytes: 0.5 * gib) }
        var m = PileTests.mac(apps)
        m.disk = .init(totalBytes: 245e9, freeBytes: 2e9)
        let p = DesktopPile(m)
        expect(
            p.apps.count == DesktopPile.most && p.apps[0].name == "Big"
                && p.apps.dropFirst().allSatisfy { $0.name.hasPrefix("A") })
        expect(!p.line.contains("Big is"))  // the disk is the problem, so no app is blamed
        expect(p.line.contains("Open LapDoc"))
    }
    static func desktopBlamesOnlyWhenTrue() {
        var m = PileTests.mac([
            .init(name: "Web", kind: .browser, bundleID: "w", memoryBytes: 3 * gib),
            .init(name: "Pics", bundleID: "p", memoryBytes: 1 * gib),
        ])
        expect(
            DesktopPile(m).line == "Web holds the most memory of these: 3 GB. Your Mac is coping."
                && DesktopPile(m).mood == .healthy)
        m.memory = .init(
            totalBytes: 8 * gib, pressure: .critical, swapUsedBytes: 5 * gib, swapBytesPerSecond: 60e6)
        expect(DesktopPile(m).line == "Memory is full. Web is the biggest part of it.")
        m.apps = nil
        expect(DesktopPile(m).line == "I couldn't read which apps are open." && DesktopPile(m).apps.isEmpty)
        m.apps = [.init(name: "Tiny", bundleID: "t", memoryBytes: 0.1 * gib)]
        m.memory = .init(totalBytes: 8 * gib)
        expect(DesktopPile(m).line == "None of your apps is taking much right now.")
        m.memory = nil
        expect(DesktopPile(m).apps.isEmpty)
    }
}
