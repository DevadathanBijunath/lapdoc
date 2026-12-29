import Diagnosis
import SwiftUI

struct LaptopDoctorApp: App {
    @StateObject private var model = Model()
    var body: some Scene {
        Window("Laptop Doctor", id: "main") {
            MainView().environmentObject(model)
                .frame(minWidth: 820, idealWidth: 900, minHeight: 540, idealHeight: 600)
                .preferredColorScheme(.light)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 900, height: 600)
        .commands {
            CommandGroup(after: .appInfo) { Button("Check My Mac") { model.check() }.keyboardShortcut("r") }
        }
    }
}

struct MainView: View {
    @EnvironmentObject var model: Model
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var asking: Fix?
    @State private var showCard = false
    @State private var up = false
    private let petSize: CGFloat = 330

    var body: some View {
        GeometryReader { g in
            let petX: CGFloat = 4, petY = (g.size.height - petSize) / 2 - 6
            ZStack(alignment: .topLeading) {
                Backdrop(lightAt: UnitPoint(x: (petX + petSize / 2) / g.size.width, y: 0.5))
                    .ignoresSafeArea()
                Pet(mood: model.mood).frame(width: petSize, height: petSize)
                    .id(model.mood).transition(.opacity)
                    .offset(x: petX, y: petY + (up ? -8 : 0))
                content.frame(width: g.size.width - petX - petSize - 26, height: g.size.height)
                    .offset(x: petX + petSize + 6)
            }
        }
        .ignoresSafeArea()
        .onChange(of: model.phase) { _, p in
            // The only repeating movement, and only while checking.
            if p == .checking, !still { withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { up = true } }
            else { withAnimation(.easeOut(duration: 0.5)) { up = false } }
        }
        .alert(asking?.title ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { fix in
            Button(fix.title) { model.perform(fix) }
            Button("Not Now", role: .cancel) {}
        } message: { Text($0.explanation) }
        .sheet(isPresented: $showCard) {
            if case .done(let d) = model.phase { CardSheet(diagnosis: d, machine: model.machine, isExample: model.example != nil) }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .ready:
            VStack(alignment: .leading, spacing: 16) {
                Text("Why is my Mac slow?").font(.system(size: 38, weight: .semibold)).tracking(-0.6)
                Text("I'll watch it for a few seconds and tell you the main reason, in plain words.")
                    .font(.system(size: 16)).foregroundStyle(Look.soft).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                Button("Check My Mac") { model.check() }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction).padding(.top, 6)
                Text("Nothing is changed, and nothing leaves this Mac.").font(.system(size: 12)).foregroundStyle(Look.faint)
            }
            .foregroundStyle(Look.ink).padding(.trailing, 40).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case .checking:
            VStack(alignment: .leading, spacing: 10) {
                Text("Looking around…").font(.system(size: 32, weight: .semibold)).tracking(-0.4)
                Text("Watching memory, the processor, heat and disk space.").font(.system(size: 16)).foregroundStyle(Look.soft)
            }
            .foregroundStyle(Look.ink).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case .done(let d):
            GeometryReader { g in
                ScrollView { ResultView(d: d, ask: { asking = $0 }, share: { showCard = true })
                    .padding(.vertical, 40).padding(.leading, 24).padding(.trailing, 22).frame(minHeight: g.size.height) }
                .scrollIndicators(.automatic)
                .padding(.leading, -24)      // room for the panel's shadow
            }
        }
    }
}

struct ResultView: View {
    @EnvironmentObject var model: Model
    let d: Diagnosis
    let ask: (Fix) -> Void
    let share: () -> Void
    @State private var open: Cause?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.example != nil {
                Text("Example readings, not this Mac").font(.system(size: 12, weight: .medium)).foregroundStyle(Look.accent).padding(.bottom, 8)
            }
            Text(d.headline).font(.system(size: 34, weight: .semibold)).tracking(-0.5).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                if let lead = d.lead {
                    ForEach(lead.evidence, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
                    Text(sureness(lead.confidence)).foregroundStyle(Look.faint)
                } else { Text(d.detail).fixedSize(horizontal: false, vertical: true) }
            }
            .font(.system(size: 15)).lineSpacing(3).foregroundStyle(Look.soft).padding(.top, 12)

            if let fix = d.lead?.fix, fix.action == .advice {
                Text(fix.title).font(.system(size: 15, weight: .semibold)).padding(.top, 16)
            }
            HStack(spacing: 10) {
                if let fix = d.lead?.fix, fix.action != .advice {
                    Button(fix.title + "…") { ask(fix) }.buttonStyle(MainButton())
                    Button("Check Again") { model.check() }.buttonStyle(QuietButton())
                } else { Button("Check Again") { model.check() }.buttonStyle(MainButton()) }
                Button("Save as Image…", action: share).buttonStyle(QuietButton())
            }
            .padding(.top, 20)
            if let note = model.note { Text(note).font(.system(size: 13)).foregroundStyle(Look.accent).padding(.top, 12) }

            if !d.others.isEmpty {
                Text("Also noticed").font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.soft).padding(.top, 30).padding(.bottom, 8)
                VStack(spacing: 0) {
                    ForEach(d.others) { f in
                        if f.id != d.others.first?.id { Divider().overlay(Look.ink.opacity(0.05)).padding(.horizontal, 16) }
                        Row(f: f, isOpen: open == f.cause, toggle: { withAnimation(.easeOut(duration: 0.2)) { open = open == f.cause ? nil : f.cause } }, ask: ask)
                    }
                }
                .glass(16)
            }
            VStack(alignment: .leading, spacing: 4) {
                if !d.checkedAndFine.isEmpty { Text("Checked and fine: " + list(d.checkedAndFine)) }
                if !d.couldNotCheck.isEmpty { Text("Couldn't check: " + list(d.couldNotCheck)) }
            }
            .font(.system(size: 12)).foregroundStyle(Look.faint).fixedSize(horizontal: false, vertical: true).padding(.top, 18)
        }
        .foregroundStyle(Look.ink).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func list(_ s: [String]) -> String { ([s[0]] + s.dropFirst().map { $0.lowercased() }).joined(separator: ", ") + "." }
}

func sureness(_ c: Confidence) -> String {
    switch c {
    case .sure: "I'm sure this is slowing it down."
    case .likely: "This is probably the main reason."
    case .maybe: "This could be the reason, but I'm not certain."
    }
}

struct Row: View {
    let f: Finding, isOpen: Bool, toggle: () -> Void, ask: (Fix) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack {
                    Text(f.title).font(.system(size: 14, weight: .medium))
                    Spacer()
                    Text(f.impact).font(.system(size: 12)).foregroundStyle(Look.faint)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Look.faint).rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(isOpen ? "Open" : "Closed")
            if isOpen {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(f.evidence, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
                    if f.fix.action == .advice { Text(f.fix.title).fontWeight(.semibold).foregroundStyle(Look.ink).padding(.top, 3) }
                    else { Button(f.fix.title + "…") { ask(f.fix) }.buttonStyle(QuietButton()).padding(.top, 6) }
                }
                .font(.system(size: 13)).foregroundStyle(Look.soft).padding(.horizontal, 16).padding(.bottom, 14)
            }
        }
    }
}
