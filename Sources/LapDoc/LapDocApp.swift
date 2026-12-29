import BunnyMotion
import Diagnosis
import SwiftUI

struct LapDocApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var model = Model()
    @ObservedObject private var watching = Watching.shared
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
                Toggle("Watch in the Background", isOn: watching.toggle)
                Divider()
                // Only here, and only on a click: never next to a problem, never as a reminder. The browser opens it, not LapDoc.
                Button("Buy Me a Coffee") { NSWorkspace.shared.open(URL(string: "https://buymeacoffee.com/devadathanb")!) }
            }
        }
        // Always visible while it watches, so nobody has to wonder whether it is running.
        MenuBarExtra("LapDoc is watching", systemImage: "hare", isInserted: watching.toggle) { WatchMenu().environmentObject(model) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) { Watching.shared.begin() }
    /// Closing the window quits, unless it was asked to keep watching.
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { !Watching.shared.isOn }
}

private struct WatchMenu: View {
    @EnvironmentObject private var model: Model
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Text("Watching quietly")
        Button("Check My Mac") { openWindow(id: "main"); NSApp.activate(); model.check() }
        Divider()
        Button("Stop Watching") { Watching.shared.isOn = false; if !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) { NSApp.terminate(nil) } }
        Button("Quit LapDoc") { NSApp.terminate(nil) }
    }
}

private extension AnyTransition {
    /// The old words leave before the new ones come.
    static let turn = asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.35).delay(0.22)), removal: .opacity.animation(.easeIn(duration: 0.14)))
}

struct MainView: View {
    @EnvironmentObject var model: Model
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var asking: Question?
    @State private var showCard = false
    @ObservedObject private var watching = Watching.shared
    @Environment(\.openWindow) private var openWindow
    @StateObject private var keeper = BunnyKeeper(mood: .sleeping)
    private let stageWidth: CGFloat = 420
    /// A step to agree to, and the thing on the pile it is about.
    struct Question { var fix: Fix, thing: String? }
    private var scenery: Scenery { Scenery(model.phase) }

    var body: some View {
        GeometryReader { g in
            let stage = CGSize(width: stageWidth, height: g.size.height)
            HStack(spacing: 0) {
                BunnyStage(keeper: keeper, room: g.size.width)
                    .overlay(alignment: .bottom) { hint }
                    .frame(width: stageWidth).zIndex(keeper.isDragging ? 1 : 0)
                content.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.trailing, 20)
            }
            .background(SceneryView(scenery: scenery))
            .onContinuousHover { hover in
                guard case .active(let p) = hover else { return keeper.look(at: nil) }
                let at = BunnyStage.units(p, in: stage)
                keeper.look(at: at)
                if p.x < stageWidth, !keeper.isDragging { (keeper.thing(at: at) == nil ? NSCursor.arrow : .openHand).set() }
            }
        }
        .ignoresSafeArea()
        .onAppear {
            keeper.setCalm(still)
            if model.phase != .ready { keeper.show(model.phase) }       // the window was closed and opened again
            Watching.shared.show = { [model] d, m in openWindow(id: "main"); NSApp.activate(); model.present(d, m) }
            keeper.ask = { asking = Question(fix: $0.fix, thing: $0.id) }
            if CommandLine.arguments.contains("--measure"), !CommandLine.arguments.contains("asleep") { model.check() }
        }
        .onChange(of: still) { _, on in keeper.setCalm(on) }
        .onChange(of: model.phase) { _, phase in keeper.show(phase) }
        .onReceive(model.live.$beats) { beats in      // it watches the pencil draw
            guard model.phase == .checking else { return }
            let n = Double(beats.count)
            keeper.look(at: Point(300 + n * 12, -330 + 90 * sin(n * 0.7)))
        }
        .alert(asking?.fix.title ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { q in
            Button(q.fix.title) { agree(q) }
            Button("Not Now", role: .cancel) { if let t = q.thing { keeper.putBack(t) } }
        } message: { Text($0.fix.explanation) }
        .sheet(isPresented: $showCard) {
            if case .done(let d) = model.phase { CardSheet(diagnosis: d, machine: model.machine, isExample: model.example != nil) }
        }
    }

    /// Next to the apps it is about, so the answer has less to read.
    @ViewBuilder private var hint: some View {
        if case .done(let d) = model.phase, d.pile.contains(where: { $0.kind == .app }) {
            Text("Drag an app off to quit it. I'll ask first.").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Look.ink)
                .padding(.bottom, 20).allowsHitTesting(false).transition(.turn)
        }
    }

    private func agree(_ q: Question) {
        guard case .quitApp(let id, _) = q.fix.action else {
            model.perform(q.fix)
            if let t = q.thing { keeper.putBack(t) }
            return
        }
        model.perform(q.fix) { closed in if closed { keeper.gone(id) } else { keeper.putBack(id) } }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .ready:
            VStack(alignment: .leading, spacing: 16) {
                Text("Why is my Mac slow?").font(.system(size: 50, weight: .bold)).tracking(-1.4).fixedSize(horizontal: false, vertical: true)
                Text("I'll watch it for a few seconds and tell you the main reason, in plain words.")
                    .font(.system(size: 17)).opacity(0.9).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                Button("Check My Mac") { model.check() }.buttonStyle(MainButton(night: true)).keyboardShortcut(.defaultAction).padding(.top, 6)
                Text("Nothing is changed, and nothing leaves this Mac.").font(.system(size: 12)).opacity(0.75)
                Toggle(isOn: watching.toggle) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tell me when it's slow").font(.system(size: 14, weight: .medium))
                        Text(watching.isOn ? "I'll keep a light watch, even with this window closed. Open LapDoc again to turn it off." : "Keeps a light watch in the background. Off unless you turn it on.")
                            .font(.system(size: 12)).opacity(0.75).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(width: 330, alignment: .leading)      // so the switch stays put when the words change
                }
                .toggleStyle(.switch).tint(BunnyDrawing.caramel).environment(\.colorScheme, .dark).padding(.top, 18)
            }
            .foregroundStyle(.white).padding(.trailing, 40).padding(.bottom, 40).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).transition(.turn)
        case .checking:
            LiveView(live: model.live).padding(.trailing, 34).padding(.bottom, 30).frame(maxWidth: 520, maxHeight: .infinity, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading).transition(.turn)
        case .done(let d):
            ResultView(d: d, ask: { asking = Question(fix: $0, thing: nil) }, share: { showCard = true }).transition(.turn)
        }
    }
}
