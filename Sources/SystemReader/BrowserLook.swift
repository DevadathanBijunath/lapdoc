import AppKit
import Diagnosis

/// Looks for the one heavy page. Runs only when a full check has already pointed at a browser.
public enum BrowserLook {
    /// Watches one browser's page processes for two seconds.
    /// `nil` for anything that isn't a browser it can read.
    public static func heaviestPage(in bundleID: String) async -> HeavyPage? {
        let copies = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        guard Diagnosis.browsers.contains(bundleID),
            let app = copies.first(where: { $0.activationPolicy == .regular }),
            let path = app.bundleURL?.path,
            let before = SystemReader.processes()
        else { return nil }
        let start = DispatchTime.now()
        try? await Task.sleep(for: .seconds(2))
        guard let after = SystemReader.processes() else { return nil }
        let elapsed = max(SystemReader.seconds(start, .now()), 0.1)

        let pages = after.values.filter {
            SystemReader.outerApp($0.path) == path && SystemReader.isPage($0.path)
        }
        let heavy = pages.map { page in
            let cpuBefore = before[page.pid]?.cpuSeconds ?? page.cpuSeconds
            return HeavyPage(
                browser: app.localizedName ?? "your browser", bundleID: bundleID,
                memoryBytes: SystemReader.footprint(page.pid) ?? page.residentBytes,
                coresUsed: max(0, page.cpuSeconds - cpuBefore) / elapsed)
        }
        return heavy.max { heaviness($0) < heaviness($1) }
    }

    /// Whichever stands out more: a gigabyte weighs about as much as a full core.
    private static func heaviness(_ page: HeavyPage) -> Double {
        page.memoryBytes / 1_073_741_824 + page.coresUsed
    }
}
