import AppKit
import Diagnosis

/// Runs only when a full check has already pointed at a browser.
public enum BrowserLook {
    /// Watches one browser's page processes for two seconds. `nil` for anything that isn't a browser it can read.
    public static func heaviestPage(in bundleID: String) async -> HeavyPage? {
        guard Diagnosis.browsers.contains(bundleID),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first(where: { $0.activationPolicy == .regular }),
              let path = app.bundleURL?.path, let before = SystemReader.processes() else { return nil }
        let start = DispatchTime.now()
        try? await Task.sleep(for: .seconds(2))
        guard let after = SystemReader.processes() else { return nil }
        let elapsed = max(SystemReader.seconds(start, .now()), 0.1)
        let pages = after.values.filter { SystemReader.outerApp($0.path) == path && SystemReader.isPage($0.path) }.map { p in
            HeavyPage(browser: app.localizedName ?? "your browser", bundleID: bundleID, memoryBytes: SystemReader.footprint(p.pid) ?? p.residentBytes,
                      coresUsed: max(0, p.cpuSeconds - (before[p.pid]?.cpuSeconds ?? p.cpuSeconds)) / elapsed)
        }
        // Whichever stands out more: a gigabyte weighs about as much as a full core.
        return pages.max { $0.memoryBytes / 1_073_741_824 + $0.coresUsed < $1.memoryBytes / 1_073_741_824 + $1.coresUsed }
    }
}
