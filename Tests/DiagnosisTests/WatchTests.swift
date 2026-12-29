@testable import Diagnosis
@testable import SystemReader

private let GiB = 1_073_741_824.0
private let slow = Glance(pressure: .warning, busy: 0.3), fine = Glance(pressure: .normal, busy: 0.2, swapBytesPerSecond: 0, freeBytes: 90e9, heat: .normal)
private func full(_ change: (inout Measurements) -> Void = { _ in }) -> Diagnosis {
    var m = Measurements(memory: .init(totalBytes: 8 * GiB, pressure: .warning, swapBytesPerSecond: 60e6), cpu: .init(cores: 8, busy: 0.3),
                         apps: [.init(name: "Google Chrome", kind: .browser, bundleID: "com.google.Chrome", memoryBytes: 3 * GiB, pageProcesses: 20)],
                         disk: .init(totalBytes: 500e9, freeBytes: 200e9), heat: .normal, lowPowerMode: false, uptimeDays: 1, startupHelpers: 1)
    change(&m); return Diagnoser.diagnose(m)
}

enum WatchTests {
    static func aShortBurstIsIgnored() {
        var w = Watcher()
        for (i, g) in [slow, slow, fine, slow, slow, fine].enumerated() { expect(!w.see(g, at: Double(i) * 30)) }
    }
    static func unreadableIsNotSlow() {
        var w = Watcher()
        for i in 0..<10 { expect(!w.see(Glance(), at: Double(i) * 30)) }
    }
    static func lastingTroubleGetsOneLookThenARest() {
        var w = Watcher(), looks: [Double] = []
        for i in 0..<60 where w.see(slow, at: Double(i) * 30) { looks.append(Double(i) * 30) }
        expect(looks.first == 60)
        expect(zip(looks, looks.dropFirst()).allSatisfy { $1 - $0 >= Watcher.restAfterLook })
    }
    static func itStaysQuietAfterTelling() {
        var w = Watcher()
        for i in 0..<3 { _ = w.see(slow, at: Double(i) * 30) }
        expect(w.shouldTell(full(), at: 70))
        for i in 3..<120 { expect(!w.see(slow, at: Double(i) * 30)) }
        expect(!w.shouldTell(full(), at: 4000))                      // the same thing, an hour later
        expect(w.shouldTell(full(), at: 70 + Watcher.sameAgain))
    }
    static func itOnlyInterruptsForAClearProblem() {
        var w = Watcher()
        expect(!w.shouldTell(full { $0.memory = .init(totalBytes: 16 * GiB) }, at: 0))                                     // healthy
        expect(!w.shouldTell(full { $0.memory = .init(totalBytes: 16 * GiB, swapBytesPerSecond: 6e6) }, at: 0))            // only maybe
        expect(!w.shouldTell(full { $0.memory = nil; $0.cpu = nil }, at: 0))                                               // couldn't tell
        expect(w.shouldTell(full { $0.memory = .init(totalBytes: 16 * GiB); $0.disk?.freeBytes = 2e9 }, at: 0))
    }
    static func onlyABrowserInTroubleIsInspected() {
        expect(full().browserToInspect == "com.google.Chrome")
        expect(full { $0.memory = .init(totalBytes: 16 * GiB) }.browserToInspect == nil)
        expect(full { $0.memory = .init(totalBytes: 16 * GiB); $0.disk?.freeBytes = 2e9 }.browserToInspect == nil)
    }
    static func theCardNamesAHeavyPageOnlyWhenOneStandsOut() {
        func page(_ gib: Double, _ cores: Double, _ id: String = "com.google.Chrome") -> String? {
            Notice(full(), page: .init(browser: "Google Chrome", bundleID: id, memoryBytes: gib * GiB, coresUsed: cores))?.detail
        }
        expect(page(1.4, 0)?.hasPrefix("One page or extension in Google Chrome is using about 1.4 GB of memory.") == true)
        expect(page(1.4, 0)?.contains("Task Manager") == true && page(1.4, 0, "com.brave.Browser")?.contains("Task Manager") == false)
        expect(page(0.2, 0.95)?.contains("a lot of the processor") == true)
        expect(page(0.2, 0.1) == Notice(full())?.detail)
        expect(Notice(full())?.detail.contains("Closing tabs you don't need in Google Chrome") == true)
        expect(Notice(full { $0.apps = [.init(name: "Photos", bundleID: "com.apple.Photos", memoryBytes: 2 * GiB)] })?.detail.contains("Closing Photos could help") == true)
    }
    static func pageProcessesAreRecognised() {
        expect(SystemReader.isPage("/Applications/Google Chrome.app/Contents/Frameworks/X/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"))
        expect(!SystemReader.isPage("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"))
    }
    static let all: [(String, () -> Void)] = [
        ("a short burst is ignored", aShortBurstIsIgnored), ("unreadable is not slow", unreadableIsNotSlow),
        ("lasting trouble gets one look, then a rest", lastingTroubleGetsOneLookThenARest), ("it stays quiet after telling", itStaysQuietAfterTelling),
        ("it only interrupts for a clear problem", itOnlyInterruptsForAClearProblem), ("only a browser in trouble is inspected", onlyABrowserInTroubleIsInspected),
        ("the card names a heavy page only when one stands out", theCardNamesAHeavyPageOnlyWhenOneStandsOut), ("page processes are recognised", pageProcessesAreRecognised),
    ]
}
