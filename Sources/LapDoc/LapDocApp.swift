import Diagnosis
import SwiftUI

/// The app: one window, the menus, and the hare in the menu bar. What is in the window is in MainView.swift.

struct LapDocApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var model = Model()
    @ObservedObject private var watching = Watching.shared
    @ObservedObject private var desk = DesktopBunny.shared
    /// Always there while something of LapDoc runs without its window, so nobody has to wonder.
    /// Taking it away turns that off.
    private var inMenuBar: Binding<Bool> {
        Binding(
            get: { watching.isOn || desk.isVisiting },
            set: { if !$0 { watching.toggle.wrappedValue = false } })
    }
    var body: some Scene {
        Window("LapDoc", id: "main") {
            MainView().environmentObject(model)
                .frame(minWidth: 900, idealWidth: 980, minHeight: 600, idealHeight: 660)
                .preferredColorScheme(.light)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 980, height: 660)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check My Mac") { model.check() }.keyboardShortcut("r")
                KickMenu(
                    apps: {
                        if case .done(let d) = model.phase { d.pile.filter(\.canBeKicked) } else { [] }
                    }()
                ) { model.picked = $0 }
                Divider()
                Toggle("Tell Me When It's Slow", isOn: watching.toggle)
                Divider()
                // Only here, and only on a click: never next to a problem, never as a reminder. The browser
                // opens it, not LapDoc.
                Button("Buy Me a Coffee") {
                    NSWorkspace.shared.open(URL(string: "https://buymeacoffee.com/devadathanb")!)
                }
            }
        }
        MenuBarExtra("LapDoc", systemImage: "hare", isInserted: inMenuBar) {
            WatchMenu().environmentObject(model)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        Watching.shared.begin()
        DesktopBunny.shared.begin()
    }
    /// Closing the window quits, unless it was asked to keep watching.
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool {
        !Watching.shared.isOn && !DesktopBunny.shared.isVisiting
    }
}

/// The same question as tapping an app, for the keyboard.
private struct KickMenu: View {
    let apps: [Load]
    let ask: (Load) -> Void
    var body: some View {
        Menu("Kick Out") {
            ForEach(apps) { l in
                Button("\(l.name), \(l.amount)…") { ask(l) }.keyboardShortcut(
                    l.id == apps.first?.id ? KeyboardShortcut("k") : nil)
            }
        }
        .disabled(apps.isEmpty)
    }
}

private struct WatchMenu: View {
    @EnvironmentObject private var model: Model
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var watching = Watching.shared
    @ObservedObject private var desk = DesktopBunny.shared
    private func check() {
        openWindow(id: "main")
        NSApp.activate()
        model.check()
    }
    var body: some View {
        if watching.isOn { Text("Watching quietly") }
        Button("Check My Mac", action: check)
        Divider()
        if desk.isVisiting {
            KickMenu(apps: desk.apps) { desk.ask($0) }
            Button("Send the Bunny Away") { desk.leave() }
        }
        Toggle(
            "Tell Me When It's Slow",
            isOn: Binding(
                get: { watching.isOn },
                set: {
                    watching.isOn = $0
                    endIfDone()
                }))
        Divider()
        Button("Quit LapDoc") { NSApp.terminate(nil) }
    }
    /// Not watching and no window: nothing is left to do.
    private func endIfDone() {
        if !watching.isOn, !desk.isVisiting,
            !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain })
        {
            NSApp.terminate(nil)
        }
    }
}
