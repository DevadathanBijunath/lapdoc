import BunnyMotion
import Diagnosis
import SwiftUI

struct LapDocApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var model = Model()
    @ObservedObject private var watching = Watching.shared
    @ObservedObject private var desk = DesktopBunny.shared
    /// Always there while something of LapDoc runs without its window, so nobody has to wonder. Taking it away turns that off.
    private var inMenuBar: Binding<Bool> { Binding(get: { watching.isOn || desk.isOn }, set: { if !$0 { watching.toggle.wrappedValue = false; desk.toggle.wrappedValue = false } }) }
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
                KickMenu(apps: { if case .done(let d) = model.phase { d.pile.filter(\.canBeKicked) } else { [] } }()) { model.picked = $0 }
                Divider()
                Toggle("Watch in the Background", isOn: watching.toggle)
                Toggle("Bunny on the Desktop", isOn: desk.toggle)
                Divider()
                // Only here, and only on a click: never next to a problem, never as a reminder. The browser opens it, not LapDoc.
                Button("Buy Me a Coffee") { NSWorkspace.shared.open(URL(string: "https://buymeacoffee.com/devadathanb")!) }
            }
        }
        MenuBarExtra("LapDoc", systemImage: "hare", isInserted: inMenuBar) { WatchMenu().environmentObject(model) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) { Watching.shared.begin(); DesktopBunny.shared.begin() }
    /// Closing the window quits, unless it was asked to keep watching or to stay on the desktop.
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { !Watching.shared.isOn && !DesktopBunny.shared.isOn }
}

/// The same question as tapping an app, for the keyboard.
private struct KickMenu: View {
    let apps: [Load], ask: (Load) -> Void
    var body: some View {
        Menu("Kick Out") {
            ForEach(apps) { l in Button("\(l.name), \(l.amount)…") { ask(l) }.keyboardShortcut(l.id == apps.first?.id ? KeyboardShortcut("k") : nil) }
        }
        .disabled(apps.isEmpty)
    }
}

private struct WatchMenu: View {
    @EnvironmentObject private var model: Model
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var watching = Watching.shared
    @ObservedObject private var desk = DesktopBunny.shared
    private func check() { openWindow(id: "main"); NSApp.activate(); model.check() }
    var body: some View {
        if watching.isOn { Text("Watching quietly") }
        Button("Check My Mac", action: check)
        Divider()
        if desk.isOn {
            Button(desk.isHidden ? "Show the Bunny" : "Hide the Bunny") { desk.isHidden.toggle() }
            KickMenu(apps: desk.apps) { desk.ask($0) }
        }
        Toggle("Bunny on the Desktop", isOn: Binding(get: { desk.isOn }, set: { desk.isOn = $0; endIfDone() }))
        Toggle("Watch in the Background", isOn: Binding(get: { watching.isOn }, set: { watching.isOn = $0; endIfDone() }))
        Divider()
        Button("Quit LapDoc") { NSApp.terminate(nil) }
    }
    /// With both off and no window, nothing is left to do.
    private func endIfDone() {
        if !watching.isOn, !desk.isOn, !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) { NSApp.terminate(nil) }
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
    @State private var kicking: Load?
    @State private var showCard = false
    @ObservedObject private var watching = Watching.shared
    @ObservedObject private var desk = DesktopBunny.shared
    @Environment(\.openWindow) private var openWindow
    @StateObject private var keeper = BunnyKeeper(mood: .sleeping)
    @State private var tried = false
    private let stageWidth: CGFloat = 420
    /// A step to agree to, and the thing on the pile it is about.
    struct Question { var fix: Fix, thing: String? }
    private var scenery: Scenery { Scenery(model.phase) }

    var body: some View {
        GeometryReader { g in
            let stage = CGSize(width: stageWidth, height: g.size.height)
            HStack(spacing: 0) {
                BunnyStage(keeper: keeper, isAsking: kicking != nil, room: g.size.width)
                    .overlay(alignment: .bottom) { hint }
                    .frame(width: stageWidth).zIndex(keeper.isRoomy ? 1 : 0)
                content.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.trailing, 20)
            }
            .background(SceneryView(scenery: scenery))
            .overlay(alignment: .topLeading) { if let l = kicking { note(l, stage, g.size) } }
            .onContinuousHover { hover in
                guard case .active(let p) = hover else { return keeper.look(at: nil) }
                let at = BunnyStage.units(p, in: stage)
                keeper.look(at: at)
                if p.x < stageWidth, !keeper.isRoomy { (keeper.thing(at: at) == nil ? NSCursor.arrow : .openHand).set() }
            }
        }
        .ignoresSafeArea()
        .onAppear {
            keeper.setCalm(still)
            if model.phase != .ready { keeper.show(model.phase) }       // the window was closed and opened again
            Watching.shared.show = { [model] d, m in openWindow(id: "main"); NSApp.activate(); model.present(d, m) }
            DesktopBunny.shared.openLapDoc = { [model] in openWindow(id: "main"); NSApp.activate(); model.check() }
            keeper.ask = { if $0.canBeKicked { kicking = $0 } else { asking = Question(fix: $0.fix, thing: $0.id) } }
            if CommandLine.arguments.contains("--measure"), !CommandLine.arguments.contains("asleep") { model.check() }
        }
        .onChange(of: still) { _, on in keeper.setCalm(on) }
        .onChange(of: model.phase) { _, phase in kicking = nil; keeper.show(phase); if case .done = phase { tryIt() } }
        .onChange(of: model.picked) { _, l in if let l { kicking = l; model.picked = nil } }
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
            Text("Tap an app to have it kicked out, or throw it. I'll ask first.").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Look.ink)
                .padding(.bottom, 20).allowsHitTesting(false).transition(.turn)
        }
    }

    private func agree(_ q: Question) {
        guard case .quitApp(let id, _) = q.fix.action else {
            model.perform(q.fix)
            if let t = q.thing { keeper.putBack(t) }
            return
        }
        keeper.brace(id)
        model.perform(q.fix) { $0 == .closed ? keeper.closed(id) : keeper.stayed(id) }
    }

    /// Next to the app it is about.
    private func note(_ l: Load, _ stage: CGSize, _ window: CGSize) -> some View {
        let k = BunnyStage.scale(stage), f = BunnyStage.floor(stage), it = keeper.item(l.id), at = it?.at ?? Point(0, -300), half = it?.half ?? 60
        let size = AskBubble.size, right = f.x + (at.x + half) * k + 18, left = f.x + (at.x - half) * k - 18 - size.width
        let x = right + size.width < window.width - 12 ? right : max(12, left), y = min(window.height - size.height - 14, max(44, f.y + at.y * k - 60))
        return AskBubble(load: l) { yes in
            kicking = nil
            if yes { agree(Question(fix: l.fix, thing: l.id)) } else { keeper.putBack(l.id) }
        }
        .offset(x: x, y: y).transition(still ? .opacity : .scale(scale: 0.9, anchor: .leading).combined(with: .opacity))
    }

    /// Plays `--try` for pictures and tests.
    private func tryIt() {
        guard let act = Trying.act, case .done(let d) = model.phase, let l = d.pile.first(where: \.canBeKicked), !tried else { return }
        tried = true
        Task {
            try? await Task.sleep(for: .seconds(5))
            if act.hasPrefix("throw") {
                keeper.drag(l, to: Point(120, -420)); try? await Task.sleep(for: .seconds(0.4))
                keeper.drop(l, speed: Point(1500, -700))
            } else { kicking = l }
            try? await Task.sleep(for: .seconds(2))
            guard kicking != nil else { return }
            kicking = nil
            if act.hasSuffix("keep") { keeper.putBack(l.id) } else { agree(Question(fix: l.fix, thing: l.id)) }
        }
    }

    private func option(_ title: String, _ words: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .medium))
                Text(words).font(.system(size: 12)).opacity(0.75).fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 330, alignment: .leading)      // so the switch stays put when the words change
        }
        .toggleStyle(.switch).tint(BunnyDrawing.caramel).environment(\.colorScheme, .dark)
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
                VStack(alignment: .leading, spacing: 14) {
                    option("Tell me when it's slow", watching.isOn ? "I'll keep a light watch, even with this window closed. Open LapDoc again to turn it off." : "Keeps a light watch in the background. Off unless you turn it on.", watching.toggle)
                    option("Put the bunny on my desktop", desk.isOn ? "It's at the bottom of your screen. The hare in the menu bar hides it." : "It carries your biggest apps, and kicks one out if you say so.", desk.toggle)
                }
                .padding(.top, 14)
            }
            .foregroundStyle(.white).padding(.trailing, 40).padding(.bottom, 40).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).transition(.turn)
        case .checking:
            LiveView(live: model.live).padding(.trailing, 34).padding(.bottom, 30).frame(maxWidth: 520, maxHeight: .infinity, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading).transition(.turn)
        case .done(let d):
            ResultView(d: d, ask: { asking = Question(fix: $0, thing: nil) }, share: { showCard = true }).transition(.turn)
        }
    }
}
