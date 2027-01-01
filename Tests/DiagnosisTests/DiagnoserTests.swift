@testable import Diagnosis
@testable import SystemReader

private let GiB = 1_073_741_824.0
private let GB = 1e9
private let MB = 1e6

private func healthy() -> Measurements {
    Measurements(
        memory: .init(totalBytes: 16 * GiB), cpu: .init(cores: 8, busy: 0.12),
        apps: [.init(name: "Notes", bundleID: "com.apple.Notes", coresUsed: 0.05, memoryBytes: 0.2 * GiB)],
        disk: .init(totalBytes: 500 * GB, freeBytes: 200 * GB), heat: .normal, lowPowerMode: false,
        uptimeDays: 3, startupHelpers: 4, machine: .init(chip: "Apple M3", isIntel: false))
}
private func diagnose(_ change: (inout Measurements) -> Void) -> Diagnosis {
    var m = healthy()
    change(&m)
    return Diagnoser.diagnose(m)
}

enum DiagnoserTests {
    static func healthyMacIsToldNothingIsWrong() {
        let d = diagnose { _ in }
        expect(d.verdict == .healthy && d.mood == .healthy && d.lead == nil)
        expect(d.others.isEmpty && d.couldNotCheck.isEmpty)
        expect(d.checkedAndFine.contains("Memory") && d.checkedAndFine.contains("Heat"))
    }

    static func oldButFineIsNotBlamed() {
        let d = diagnose {
            $0.machine = .init(chip: "Intel Core i5", isIntel: true)
            $0.memory = .init(totalBytes: 8 * GiB)
        }
        expect(d.verdict == .healthy)
        expect(!d.others.contains { $0.cause == .oldChip || $0.cause == .smallMemory })
    }

    static func oldAndWorkingHardIsMentionedButNeverLeads() {
        let d = diagnose {
            $0.machine = .init(chip: "Intel", isIntel: true)
            $0.cpu = .init(cores: 4, busy: 0.95)
        }
        expect(d.lead?.cause == .busyOverall)
        expect(d.others.contains { $0.cause == .oldChip })
    }

    static func leftoverSwapAloneIsNotAProblem() {
        let d = diagnose {
            $0.memory = .init(totalBytes: 8 * GiB, swapUsedBytes: 5 * GiB, swapBytesPerSecond: 0)
        }
        expect(d.verdict == .healthy)
        expect(d.others.first?.cause == .memoryFull)
        expect(!d.checkedAndFine.contains("Memory"))
    }

    static func activeSwappingIsAProblemEvenWhenMacOSSaysNormal() {
        let d = diagnose {
            $0.memory = .init(
                totalBytes: 8 * GiB, pressure: .normal, swapUsedBytes: 4 * GiB, swapBytesPerSecond: 80 * MB)
        }
        expect(d.lead?.cause == .memoryFull && d.mood == .sick)
        expect(d.lead?.confidence == .likely)  // the signals disagree, so not "sure"
        expect(d.lead!.evidence.contains { $0.contains("80 MB") })
    }

    static func memoryFixNamesTheBiggestAppThatCanQuit() {
        let d = diagnose {
            $0.memory = .init(totalBytes: 8 * GiB, pressure: .critical)
            $0.apps = [
                .init(name: "WindowServer", kind: .system, memoryBytes: 5 * GiB),
                .init(name: "Chrome", kind: .browser, bundleID: "c", memoryBytes: 3 * GiB, pageProcesses: 10),
                .init(name: "Notes", bundleID: "n", memoryBytes: 1 * GiB),
            ]
        }
        expect(d.lead?.fix.action == .quitApp(bundleID: "c", name: "Chrome"))
        expect(d.mood == .verySick)
    }

    static func memoryFixDoesNotPickOnATinyApp() {
        let d = diagnose { $0.memory = .init(totalBytes: 8 * GiB, pressure: .critical) }
        expect(d.lead?.fix.action == .openActivityMonitor)
    }

    static func severalCausesAreRankedWithOneLead() {
        let d = diagnose {
            $0.memory = .init(
                totalBytes: 8 * GiB, pressure: .warning, swapUsedBytes: 5 * GiB, swapBytesPerSecond: 60 * MB)
            $0.disk = .init(totalBytes: 245 * GB, freeBytes: 4 * GB)
            $0.uptimeDays = 20
            $0.lowPowerMode = true
            $0.apps = [
                .init(
                    name: "Chrome", kind: .browser, bundleID: "c", memoryBytes: 2.5 * GiB, pageProcesses: 60)
            ]
        }
        expect(d.lead?.cause == .memoryFull)
        expect(d.others.map(\.cause) == [.diskFull, .browserHeavy, .lowPower, .smallMemory, .longUptime])
        expect(d.others.map(\.weight) == d.others.map(\.weight).sorted(by: >))
    }

    static func missingEverythingIsUnsureNotHealthy() {
        let d = Diagnoser.diagnose(Measurements())
        expect(d.verdict == .unsure && d.mood == .sleeping && d.lead == nil)
        expect(d.checkedAndFine.isEmpty)
        expect(d.couldNotCheck.contains("Memory") && d.couldNotCheck.contains("Processor"))
    }

    static func missingMemoryNeverClaimsHealthy() {
        expect(diagnose { $0.memory = nil }.verdict == .unsure)
        expect(
            diagnose {
                $0.memory = .init(
                    totalBytes: 8 * GiB, pressure: nil, swapUsedBytes: nil, swapBytesPerSecond: nil)
            }.verdict == .unsure)
    }

    static func aFoundProblemStillLeadsWhenOtherReadingsAreMissing() {
        let d = diagnose {
            $0.memory = nil
            $0.disk = .init(totalBytes: 245 * GB, freeBytes: 1 * GB)
        }
        expect(d.lead?.cause == .diskFull && d.couldNotCheck == ["Memory"])
    }

    static func missingHeatIsListedNotCalledFine() {
        let d = diagnose { $0.heat = nil }
        expect(d.verdict == .healthy && d.couldNotCheck == ["Heat"] && !d.checkedAndFine.contains("Heat"))
    }

    static func oneBusyAppLeads() {
        let d = diagnose {
            $0.cpu = .init(cores: 8, busy: 0.8)
            $0.apps = [.init(name: "Encoder", bundleID: "e", coresUsed: 5.6)]
        }
        expect(d.lead?.cause == .busyApp && d.lead!.evidence[0].contains("70%"))
    }

    static func oneBusyCoreOnAnIdleMacIsOnlyANote() {
        let d = diagnose { $0.apps = [.init(name: "Script", kind: .tool, coresUsed: 1.0)] }
        expect(d.verdict == .healthy && d.others.first?.cause == .busyApp)
    }

    static func manyBrowserProcessesWithRoomToSpareIsOnlyANote() {
        let d = diagnose {
            $0.apps = [
                .init(name: "Chrome", kind: .browser, bundleID: "c", memoryBytes: 2 * GiB, pageProcesses: 70)
            ]
        }
        expect(d.verdict == .healthy && d.others.map(\.cause) == [.browserHeavy])
    }

    static func heatPowerIndexingAndUptime() {
        expect(diagnose { $0.heat = .hot }.lead?.cause == .hot)
        expect(diagnose { $0.heat = .warm }.verdict == .healthy)
        expect(diagnose { $0.lowPowerMode = true }.lead?.cause == .lowPower)
        expect(
            diagnose { $0.apps = [.init(name: "mds_stores", kind: .indexing, coresUsed: 2.5)] }.lead?.cause
                == .indexing)
        expect(diagnose { $0.uptimeDays = 90 }.verdict == .healthy)
        expect(diagnose { $0.startupHelpers = 30 }.verdict == .healthy)
    }

    static func bigDiskWithLittlePercentFreeIsFine() {
        expect(diagnose { $0.disk = .init(totalBytes: 4000 * GB, freeBytes: 150 * GB) }.others.isEmpty)
    }

    static func someSwappingWhileMacOSIsCalmIsWordedCarefully() {
        let d = diagnose {
            $0.memory = .init(
                totalBytes: 8 * GiB, pressure: .normal, swapUsedBytes: 4 * GiB, swapBytesPerSecond: 8 * MB)
        }
        expect(
            d.lead?.title == "Memory may be running short" && d.lead?.confidence == .maybe && d.mood == .tired
        )
        expect(d.others.first { $0.cause == .smallMemory }?.confidence == .maybe)
    }

    static func fairlyBusyProcessorIsNotCalledFine() {
        let d = diagnose { $0.cpu = .init(cores: 6, busy: 0.75) }
        expect(d.verdict == .healthy && !d.checkedAndFine.contains("Processor"))
        expect(d.others.first?.impact == "Just a note")
    }

    static func hiddenProgramUsingMoreThanAnyAppIsNamed() {
        let d = diagnose {
            $0.memory = .init(totalBytes: 8 * GiB, pressure: .warning, swapBytesPerSecond: 6 * MB)
            $0.apps = [
                .init(name: "java", kind: .tool, memoryBytes: 3.3 * GiB),
                .init(name: "Chat", bundleID: "x", memoryBytes: 2.8 * GiB),
            ]
        }
        expect(d.lead?.title == "Memory is running short" && d.lead?.confidence == .likely)
        expect(
            d.lead!.evidence.contains { $0.contains("java") }
                && !d.lead!.evidence.contains { $0.contains("Chat") })
        expect(d.lead?.fix.action == .openActivityMonitor)
    }

    static func parsesPs() {
        let p = SystemReader.parse(
            "  411 1204:33.50 567000 1-02:00:00 /Applications/Google Chrome.app/Contents/A Helper (Renderer).app/Contents/MacOS/x"
        )
        expect(p?.pid == 411 && p?.cpuSeconds == 72273.5)
        expect(SystemReader.outerApp(p!.path) == "/Applications/Google Chrome.app")
        expect(SystemReader.cpuTime("1-00:00:10") == 86410)
    }

    static let all: [(String, () -> Void)] = [
        ("healthyMacIsToldNothingIsWrong", healthyMacIsToldNothingIsWrong),
        ("oldButFineIsNotBlamed", oldButFineIsNotBlamed),
        ("oldAndWorkingHardIsMentionedButNeverLeads", oldAndWorkingHardIsMentionedButNeverLeads),
        ("leftoverSwapAloneIsNotAProblem", leftoverSwapAloneIsNotAProblem),
        ("activeSwappingIsAProblemEvenWhenMacOSSaysNormal", activeSwappingIsAProblemEvenWhenMacOSSaysNormal),
        ("memoryFixNamesTheBiggestAppThatCanQuit", memoryFixNamesTheBiggestAppThatCanQuit),
        ("memoryFixDoesNotPickOnATinyApp", memoryFixDoesNotPickOnATinyApp),
        ("severalCausesAreRankedWithOneLead", severalCausesAreRankedWithOneLead),
        ("missingEverythingIsUnsureNotHealthy", missingEverythingIsUnsureNotHealthy),
        ("missingMemoryNeverClaimsHealthy", missingMemoryNeverClaimsHealthy),
        (
            "aFoundProblemStillLeadsWhenOtherReadingsAreMissing",
            aFoundProblemStillLeadsWhenOtherReadingsAreMissing
        ),
        ("missingHeatIsListedNotCalledFine", missingHeatIsListedNotCalledFine),
        ("oneBusyAppLeads", oneBusyAppLeads),
        ("oneBusyCoreOnAnIdleMacIsOnlyANote", oneBusyCoreOnAnIdleMacIsOnlyANote),
        ("manyBrowserProcessesWithRoomToSpareIsOnlyANote", manyBrowserProcessesWithRoomToSpareIsOnlyANote),
        ("heatPowerIndexingAndUptime", heatPowerIndexingAndUptime),
        ("bigDiskWithLittlePercentFreeIsFine", bigDiskWithLittlePercentFreeIsFine),
        ("someSwappingWhileMacOSIsCalmIsWordedCarefully", someSwappingWhileMacOSIsCalmIsWordedCarefully),
        ("fairlyBusyProcessorIsNotCalledFine", fairlyBusyProcessorIsNotCalledFine),
        ("hiddenProgramUsingMoreThanAnyAppIsNamed", hiddenProgramUsingMoreThanAnyAppIsNamed),
        ("parsesPs", parsesPs),
    ]
}
