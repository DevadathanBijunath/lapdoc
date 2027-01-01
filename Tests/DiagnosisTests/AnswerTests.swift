@testable import Diagnosis

private let GiB = 1_073_741_824.0
private func ask(_ change: (inout Measurements) -> Void) -> Diagnosis {
    var m = Measurements(
        memory: .init(totalBytes: 8 * GiB), cpu: .init(cores: 8, busy: 0.12), apps: [],
        disk: .init(totalBytes: 245e9, freeBytes: 96e9),
        heat: .normal, lowPowerMode: false, uptimeDays: 3, startupHelpers: 4,
        machine: .init(chip: "Apple M2", isIntel: false))
    change(&m)
    return Diagnoser.diagnose(m)
}
private let safari = Measurements.AppUsage(
    name: "Safari", kind: .browser, bundleID: "s", coresUsed: 2.6, memoryBytes: 3.4 * GiB, pageProcesses: 52)
private func several() -> Diagnosis {
    ask {
        $0.memory = .init(totalBytes: 8 * GiB, pressure: .warning, swapBytesPerSecond: 48e6)
        $0.cpu?.busy = 0.71
        $0.apps = [safari]
        $0.disk?.freeBytes = 11e9
        $0.lowPowerMode = true
        $0.uptimeDays = 23
        $0.startupHelpers = 14
    }
}
private func everything(_ a: Answer) -> [String] {
    ([a.headline, a.reason, a.doubt, a.fix?.title, a.details.sureness].compactMap { $0 }) + a.details.why
        + a.details.fine + a.details.missing
        + (a.more + a.details.tips).flatMap { [$0.title] + $0.reasons + $0.fixes.map(\.title) }
}

enum AnswerTests {
    static func oneAppIsNeverListedTwice() {
        let d = several()
        let a = d.answer
        expect(d.others.filter { $0.app?.id == "s" }.count == 2)
        expect(a.headline == "Memory is full" && a.fix?.title == "Quit Safari")
        expect(
            a.reason == "Safari is using about 3.4 GB of memory and 33% of the processor, and has a lot open."
        )
        expect(a.more.map(\.id) == ["lowPower", "diskFull"])
        expect(!(a.more + a.details.tips).contains { $0.title.contains("Safari") })
    }
    static func anotherAppsProblemsShareOneEntry() {
        let big = Measurements.AppUsage(name: "Photos", bundleID: "p", memoryBytes: 4 * GiB)
        let a = ask {
            $0.memory = .init(totalBytes: 8 * GiB, pressure: .critical)
            $0.cpu?.busy = 0.71
            $0.apps = [big, safari]
        }.answer
        expect(a.reason == "Photos is using about 4 GB of memory.")
        expect(a.more.map(\.title) == ["Safari: 2 things"])
        expect(a.more.first?.fixes.map(\.title) == ["Quit Safari", "Close tabs you don't need in Safari."])
    }
    static func nothingIsLost() {
        for d in [
            several(), ask { _ in },
            ask {
                $0.memory = nil
                $0.heat = nil
                $0.uptimeDays = 40
            },
            ask {
                $0.memory = nil
                $0.disk?.freeBytes = 1e9
            },
        ] {
            let all = everything(d.answer)
            for f in ([d.lead].compactMap { $0 } + d.others) {
                expect(f.evidence.allSatisfy(all.contains))
                expect(all.contains(f.fix.title) || f.app != nil && f.app?.id == d.lead?.app?.id)
            }
            expect((d.checkedAndFine + d.couldNotCheck).allSatisfy(all.contains))
            if d.lead == nil {
                expect(([d.answer.reason] + d.answer.details.why).joined(separator: " ") == d.detail)
            }
        }
    }
    static func smallThingsWaitInDetails() {
        let a = several().answer
        expect(a.details.tips.map(\.id) == ["smallMemory", "longUptime", "startupHelpers"])
        expect(ask { $0.uptimeDays = 40 }.answer.more.isEmpty)
    }
    static func doubtNeedsNoClick() {
        expect(several().answer.doubt == nil)
        expect(
            ask { $0.memory?.swapBytesPerSecond = 6e6 }.answer.doubt
                == "This could be the reason, but I'm not certain.")
        expect(
            ask {
                $0.memory = nil
                $0.disk?.freeBytes = 1e9
            }.answer.doubt == "I couldn't check everything, so there may be another reason.")
        expect(
            ask { _ in }.answer.doubt == nil
                && ask { $0.heat = nil }.answer.doubt == "I couldn't check everything.")
        let unsure = ask { $0.memory = nil }.answer
        expect(
            unsure.headline == "I'm not sure"
                && unsure.reason == "I couldn't read enough to give you an honest answer."
                && unsure.fix == nil)
    }
    static func theReasonStaysShort() {
        let a = ask {
            $0.cpu?.busy = 0.8
            $0.apps = [
                .init(
                    name: "Video Export", bundleID: "v", coresUsed: 5,
                    hardest: .init(
                        coresUsed: 5, totalCoreSeconds: 36000, openSeconds: 7200, awakeSeconds: 7200))
            ]
        }.answer
        expect(
            a.reason
                == "It is using about 63% of the processor. It has been about this busy for most of the 2 hours since it started."
        )
        expect(
            ask { $0.memory = .init(totalBytes: 8 * GiB, pressure: .warning) }.answer.reason
                == "This Mac has 8 GB of memory, and what's open needs more.")
    }
    static func theReasonAddsToTheHeadline() {
        let tabs = Measurements.AppUsage(
            name: "Safari", kind: .browser, bundleID: "s", memoryBytes: 2.7 * GiB, pageProcesses: 60)
        let a = ask {
            $0.memory?.swapBytesPerSecond = 7e6
            $0.apps = [tabs, .init(name: "Photos", bundleID: "p", memoryBytes: 3 * GiB)]
        }.answer
        expect(
            a.headline == "Safari has a lot open"
                && a.reason
                    == "It is running 60 page processes for tabs and extensions, using about 2.7 GB of memory."
        )
        expect(a.more.map(\.id) == ["app:p"])
    }
    static let all: [(String, () -> Void)] = [
        ("one app is never listed twice", oneAppIsNeverListedTwice),
        ("another app's problems share one entry", anotherAppsProblemsShareOneEntry),
        ("nothing is lost", nothingIsLost),
        ("small things wait in Details", smallThingsWaitInDetails),
        ("doubt needs no click", doubtNeedsNoClick), ("the reason stays short", theReasonStaysShort),
        ("the reason adds to the headline", theReasonAddsToTheHeadline),
    ]
}
