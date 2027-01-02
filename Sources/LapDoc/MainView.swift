import BunnyMotion
import Diagnosis
import SwiftUI

private extension AnyTransition {
    /// The old words leave before the new ones come.
    static let turn = asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.35).delay(0.22)),
        removal: .opacity.animation(.easeIn(duration: 0.14)))
}

/// The window: the bunny on the left, and on the right what belongs to this moment: the button, the live
/// graphs, or the answer.
struct MainView: View {
    @EnvironmentObject var model: Model
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var asking: Question?
    @State private var kicking: Load?
    @State private var forcing: Model.Stuck?
    @State private var showCard = false
    @ObservedObject private var watching = Watching.shared
    @Environment(\.openWindow) private var openWindow
    @StateObject private var keeper = BunnyKeeper(mood: .sleeping)
    @State private var tried = false
    private let stageWidth: CGFloat = 420
    /// A step to agree to, and the thing on the pile it is about.
    struct Question {
        var fix: Fix
        var thing: String?
        /// The app it would stop, when that may also be forced.
        var app: Model.Stuck? {
            guard case .quitApp(let id, let name) = fix.action, !Load.isPartOfMacOS(id) else { return nil }
            return .init(id: id, name: name)
        }
    }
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
                if p.x < stageWidth, !keeper.isRoomy {
                    (keeper.thing(at: at) == nil ? NSCursor.arrow : .openHand).set()
                }
            }
        }
        .ignoresSafeArea()
        .onAppear {
            keeper.setCalm(still)
            if model.phase != .ready { keeper.show(model.phase) }  // the window was closed and opened again
            Watching.shared.show = { [model] d, m in
                openWindow(id: "main")
                NSApp.activate()
                model.present(d, m)
            }
            DesktopBunny.shared.openLapDoc = { [model] in
                openWindow(id: "main")
                NSApp.activate()
                model.check()
            }
            keeper.ask = {
                if $0.canBeKicked { kicking = $0 } else { asking = Question(fix: $0.fix, thing: $0.id) }
            }
            if CommandLine.arguments.contains("--measure"), !CommandLine.arguments.contains("asleep") {
                model.check()
            }
        }
        .onChange(of: still) { _, on in keeper.setCalm(on) }
        .onChange(of: model.phase) { _, phase in
            kicking = nil
            forcing = nil
            keeper.show(phase)
            if case .done = phase { tryIt() }
        }
        .onChange(of: model.picked) { _, l in
            if let l {
                kicking = l
                model.picked = nil
            }
        }
        .onReceive(model.live.$beats) { beats in  // it watches the pencil draw
            guard model.phase == .checking else { return }
            let n = Double(beats.count)
            keeper.look(at: Point(300 + n * 12, -330 + 90 * sin(n * 0.7)))
        }
        .alert(
            asking?.fix.title ?? "",
            isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
            presenting: asking
        ) { q in
            Button(q.fix.title) { agree(q) }
            if let app = q.app { Button("Force Quit", role: .destructive) { force(app) } }
            Button("Not Now", role: .cancel) { if let t = q.thing { keeper.putBack(t) } }
        } message: {
            Text($0.app == nil ? $0.fix.explanation : $0.fix.explanation + "\n\n" + Quitter.forceNote)
        }
        .onChange(of: model.stuck) { _, stuck in
            if stuck == nil { forcing = nil }  // it closed by itself meanwhile
        }
        .alert(
            "Force Quit \(forcing?.name ?? "")?",
            isPresented: Binding(get: { forcing != nil }, set: { if !$0 { forcing = nil } }),
            presenting: forcing
        ) { app in
            Button("Force Quit", role: .destructive) { force(app) }
            Button("Not Now", role: .cancel) {}
        } message: {
            Text(Quitter.forceWarning($0.name))
        }
        .sheet(isPresented: $showCard) {
            if case .done(let d) = model.phase {
                CardSheet(diagnosis: d, machine: model.machine, isExample: model.example != nil)
            }
        }
    }

    // MARK: - Over the bunny

    /// Next to the apps it is about, so the answer has less to read.
    @ViewBuilder private var hint: some View {
        if case .done(let d) = model.phase, d.pile.contains(where: { $0.kind == .app }) {
            Text("Tap an app to have it kicked out, or throw it. I'll ask first.")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Look.ink)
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

    private func force(_ app: Model.Stuck) {
        keeper.brace(app.id)
        model.force(app) { $0 == .closed ? keeper.closed(app.id) : keeper.stayed(app.id) }
    }

    private func act(on l: Load, _ answer: AskBubble.Answer) {
        kicking = nil
        let question = Question(fix: l.fix, thing: l.id)
        switch answer {
        case .keep: keeper.putBack(l.id)
        case .force: if let app = question.app { force(app) }
        case .quit: agree(question)
        }
    }

    /// Next to the app it is about.
    private func note(_ l: Load, _ stage: CGSize, _ window: CGSize) -> some View {
        let k = BunnyStage.scale(stage)
        let f = BunnyStage.floor(stage)
        let it = keeper.item(l.id)
        let at = it?.at ?? Point(0, -300)
        let half = it?.half ?? 60
        let size = AskBubble.size
        let right = f.x + (at.x + half) * k + 18
        let left = f.x + (at.x - half) * k - 18 - size.width
        let x = right + size.width < window.width - 12 ? right : max(12, left)
        let y = min(window.height - size.height - 14, max(44, f.y + at.y * k - 60))
        return AskBubble(load: l) { act(on: l, $0) }
        .offset(x: x, y: y).transition(
            still ? .opacity : .scale(scale: 0.9, anchor: .leading).combined(with: .opacity))
    }

    /// Plays `--try` for pictures and tests.
    private func tryIt() {
        guard let act = Trying.act, case .done(let d) = model.phase,
            let l = d.pile.first(where: \.canBeKicked), !tried
        else { return }
        tried = true
        Task {
            try? await Task.sleep(for: .seconds(5))
            if act.hasPrefix("throw") {
                keeper.drag(l, to: Point(120, -420))
                try? await Task.sleep(for: .seconds(0.4))
                keeper.drop(l, speed: Point(1500, -700))
            } else {
                kicking = l
            }
            try? await Task.sleep(for: .seconds(2))
            guard kicking != nil else { return }
            self.act(on: l, act.hasSuffix("keep") ? .keep : act == "force-now" ? .force : .quit)
            guard act == "force" else { return }
            try? await Task.sleep(for: .seconds(Leaving.patience + 2))
            forcing = model.stuck
            try? await Task.sleep(for: .seconds(3))
            guard let app = forcing else { return }
            forcing = nil
            force(app)
        }
    }

    // MARK: - The right side

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .ready:
            ready.transition(.turn)
        case .checking:
            LiveView(live: model.live)
                .padding(.trailing, 34)
                .padding(.bottom, 30)
                .frame(maxWidth: 520, maxHeight: .infinity, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.turn)
        case .done(let d):
            ResultView(d: d, ask: { asking = Question(fix: $0, thing: nil) }, share: { showCard = true },
                force: { forcing = $0 }
            )
            .transition(.turn)
        }
    }

    private var ready: some View {
        let whenOn =
            "The bunny stays out of your way, and pops up only if something is really slowing your Mac."
        let whenOff =
            "The bunny pops up on your screen, but only when it's urgent. Off unless you turn it on."
        return VStack(alignment: .leading, spacing: 16) {
            Text("Why is my Mac slow?")
                .font(.system(size: 50, weight: .bold))
                .tracking(-1.4)
                .fixedSize(horizontal: false, vertical: true)
            Text("I'll watch it for a few seconds and tell you the main reason, in plain words.")
                .font(.system(size: 17))
                .opacity(0.9)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            Button("Check My Mac") { model.check() }
                .buttonStyle(MainButton(night: true))
                .keyboardShortcut(.defaultAction)
                .padding(.top, 6)
            Text("Nothing is changed, and nothing leaves this Mac.")
                .font(.system(size: 12))
                .opacity(0.75)
            VStack(alignment: .leading, spacing: 14) {
                option("Tell me when it's slow", watching.isOn ? whenOn : whenOff, watching.toggle)
            }
            .padding(.top, 14)
        }
        .foregroundStyle(.white)
        .padding(.trailing, 40)
        .padding(.bottom, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func option(_ title: String, _ words: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .medium))
                Text(words)
                    .font(.system(size: 12))
                    .opacity(0.75)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 330, alignment: .leading)  // so the switch stays put when the words change
        }
        .toggleStyle(.switch).tint(BunnyDrawing.caramel).environment(\.colorScheme, .dark)
    }
}
