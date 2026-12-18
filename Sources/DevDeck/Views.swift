import AppKit
import SwiftUI

// MARK: - Main window

struct MainView: View {
    @EnvironmentObject private var store: ActionStore
    @ObservedObject private var art = ArtSettings.shared
    @AppStorage(Palette.key) private var paletteName = Palette.standard.rawValue
    @State private var palette = ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT_PALETTE"] != nil
    /// Sidebar panel width, dragged from the gap beside it (double-click the gap resets it).
    @AppStorage("layout.sidebarWidth") private var sidebarWidth: Double = MainView.defaultSidebar

    var body: some View {
        layout
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { store.goBack() } label: { Label("Back", systemImage: "chevron.left") }
                    .disabled(store.backStack.isEmpty).help("Back (⌘[)")
                Button { store.goForward() } label: { Label("Forward", systemImage: "chevron.right") }
                    .disabled(store.forwardStack.isEmpty).help("Forward (⌘])")
            }
            ToolbarItemGroup {
                Button { store.refreshCurrentPage() } label: { Label("Refresh", systemImage: "arrow.triangle.2.circlepath") }
                    .help("Refresh this page (⌘R) · ⌥⌘R reloads action.json / views.json")
                // Open Actions Folder lives in the File menu (⇧⌘O) and Settings, not here.
            }
        }
        // The window background (photo or rail colour) runs under the title bar too.
        .toolbarBackground(.hidden, for: .windowToolbar)
        .sheet(isPresented: $palette) { CommandPalette() }
        .background { Button("") { palette = true }.keyboardShortcut("k", modifiers: .command).opacity(0) }
        .onReceive(PlateStore.shared.$entries) { _ in DispatchQueue.main.async { Notifier.shared.planCutoffWarnings(desk: .shared, plate: .shared) } }
        .onReceive(DeskStore.shared.$snapshot) { _ in DispatchQueue.main.async { Notifier.shared.planCutoffWarnings(desk: .shared, plate: .shared) } }
        .onReceive(store.hatch.$tickets) { _ in DispatchQueue.main.async { PlateStore.shared.applySignals(store.hatch) } }
        .onAppear {
            PlateStore.shared.start()
            DeskStore.shared.start()
            store.bootstrapOnce()
            if store.selectedActionID == nil { store.selectedActionID = ActionStore.overviewID }
            // Debug snapshots: preselect a view/action id.
            if let id = ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT_SELECT"] { store.selectedActionID = id }
            // Debug: run "<action>/<command>" a few seconds after launch (for load tests).
            if let spec = ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT_RUN"], let slash = spec.lastIndex(of: "/") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    store.trigger(actionID: String(spec[..<slash]), commandID: String(spec[spec.index(after: slash)...]))
                }
            }
        }
    }

    /// The sidebar and the main pane as rounded panels floating on the window background, with gaps:
    /// a photo theme's photo, otherwise the rail colour.
    @ViewBuilder private var layout: some View {
        let photo = ThemeArt.photoActive
        ZStack {
                PhotoBackdrop().ignoresSafeArea()
                HStack(spacing: 0) {
                    SidebarView()
                        .frame(width: CGFloat(sidebarWidth))
                        .background(photo ? Theme.sideSolid.opacity(ThemeArt.panelTint(art.current.image)) : Theme.side)
                        .clipShape(RoundedRectangle(cornerRadius: Self.panelRadius, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Self.panelRadius, style: .continuous).strokeBorder(Theme.sep))
                    PanelResizeHandle(width: $sidebarWidth, gap: Self.gap, range: Self.sidebarRange, reset: Self.defaultSidebar)
                    detailColumn
                        .background(photo ? Theme.pageSolid.opacity(ThemeArt.panelTint(art.current.image)) : Theme.page)
                        .clipShape(RoundedRectangle(cornerRadius: Self.panelRadius, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Self.panelRadius, style: .continuous).strokeBorder(Theme.sep))
                }
                .padding(Self.gap)
        }
    }

    private static let gap: CGFloat = 10, panelRadius: CGFloat = 12
    static let defaultSidebar: Double = 248
    private static let sidebarRange: ClosedRange<Double> = 200...520

    // Plain stacking, not safe-area insets: a table's scroll view recomputes its content insets whenever a
    // safe-area inset is re-applied (every status probe redraws this view), which moved the rows up and down.
    private var detailColumn: some View {
        VStack(spacing: 0) {
            ShellBanner()
            detail
                // All page text can be selected and copied; clickable rows opt out (`.textSelection(.disabled)`).
                .textSelection(.enabled)
                .frame(maxHeight: .infinity)
            DrawerStrip()
        }
    }

    @ViewBuilder private var detail: some View {
        if let id = store.selectedActionID, let view = store.view(id) {
            CheckoutView(ownerID: view.id, title: view.title, subtitle: subtitle(view),
                         members: store.members(view), view: view)
                .id(id)
        } else if let id = store.selectedActionID, let action = store.action(id) {
            CheckoutView(ownerID: action.id, title: action.name,
                         subtitle: action.manifest.description ?? "", members: [action])
                .id(id)
        } else if let id = store.selectedActionID, id.hasPrefix(HatchNav.prefix) {
            HatchDetail(id: id)
        } else if let id = store.selectedActionID, id.hasPrefix(DeskNav.prefix) {
            DeskDetail(id: id).id(id)
        } else if let id = store.selectedActionID, HelperNav.owns(id) {
            HelperPage(id: id).id(id)
        } else if let id = store.selectedActionID, AreaNav.owns(id) {
            AreaPage(id: id).id(id)
        } else if store.selectedActionID == DebugNav.components {
            ComponentsGallery()
        } else if store.selectedActionID == ActionStore.overviewID {
            OverviewView().navigationTitle("Overview")
        } else {
            EmptyState()
        }
    }

    /// "~/Documents/…/worktree2 · 1 of 2 running here · 1 in main"
    private func subtitle(_ view: ViewSpec) -> String {
        let members = store.members(view)
        let here = members.filter { store.kind($0.id).isUp }.count
        let elsewhere = members.filter { store.kind($0.id) == .elsewhere }
        var parts: [String] = []
        if let dir = members.first?.contextDirs.first {
            parts.append((dir as NSString).abbreviatingWithTildeInPath)
        }
        parts.append("\(here) of \(members.count) running here")
        if let first = elsewhere.first {
            parts.append("\(elsewhere.count) in \(store.otherCheckoutName(first))")
        }
        return parts.joined(separator: " · ")
    }
}

/// Shell loading lives in the page (not a sidebar footer): actions stay disabled until the login shell's env is captured.
private struct ShellBanner: View {
    @EnvironmentObject private var store: ActionStore
    @State private var dismissed = false

    var body: some View {
        if !store.envReady {
            ErrorBanner(message: "Loading your login shell environment… Start and Hatch actions wait for it.", level: .info)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.sep).frame(height: 1) }
        } else if let err = ShellEnvironment.shared.captureError, !dismissed {
            ErrorBanner(message: "Login shell env not loaded; commands use a minimal PATH.", code: err, level: .warning,
                        onDismiss: { dismissed = true })
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.sep).frame(height: 1) }
        }
    }
}

private struct EmptyState: View {
    @EnvironmentObject private var store: ActionStore

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray").font(.largeTitle).foregroundStyle(.secondary)
            Text(store.actions.isEmpty ? "No actions found" : "Select an item").font(.title3)
            Text(ActionLoader.actionsDirectory.path).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            if store.actions.isEmpty {
                Button("Choose Actions Folder…") { chooseFolder() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        UserDefaults.standard.set(url.path, forKey: ActionLoader.defaultsKey)
        store.reload()
    }
}

// MARK: - Menu bar

struct MenuBarPanel: View {
    @EnvironmentObject private var store: ActionStore
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var desk = DeskStore.shared
    @ObservedObject private var plate = PlateStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let s = store.serviceSummary
            HStack(spacing: 6) {
                Text("DevDeck").font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("\(s.running) running" + (s.attention > 0 ? " · \(s.attention) need attention" : ""))
                    .font(.system(size: 11)).foregroundStyle(Theme.ink2)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            Divider()
            if let next = desk.nextCutoff, let c = next.cutoffDate {
                Button { open(DeskNav.release(next.id)) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "flag").foregroundStyle(ReleaseHeader.urgency(c).ink)
                        Text(verbatim: next.name ?? next.id).font(.dsMonoSmall).foregroundStyle(Theme.ink)
                        Spacer()
                        TagPill(text: ReleaseHeader.countdown(to: c), tag: ReleaseHeader.urgency(c))
                    }
                    .padding(.horizontal, 12).frame(height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
            }
            let running = store.hatch.jobs.filter { $0.state.isRunning }
            ForEach(running) { j in
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(j.title).font(.dsSmall).lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 12).frame(height: 24)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if !plate.open.isEmpty {
                        Text("My plate").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.ink2)
                            .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 2)
                        ForEach(plate.open.prefix(6)) { e in
                            Button { open(AreaNav.item(e.key)) } label: {
                                HStack(spacing: 7) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(ticketTitle(e.key)).font(.dsSmall).foregroundStyle(Theme.ink).lineLimit(1)
                                        Text(verbatim: "\(e.key) · \(e.nextStep ?? defaultNext(e))").font(.dsCaption).foregroundStyle(Theme.ink3).lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    PlateStagePill(stage: e.stage)
                                }
                                .padding(.horizontal, 12).frame(height: 36).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    ForEach(store.sidebarSections, id: \.title) { section in
                        Text(section.title).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.ink2)
                            .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 2)
                        ForEach(section.items) { item in
                            switch item {
                            case .view(let view): MenuViewRow(view: view, open: { open(view.id) })
                            case .action(let action): MenuActionRow(action: action, open: { open(action.id) })
                            }
                        }
                    }
                }
                .padding(.bottom, 8)
            }
            .frame(maxHeight: 460)
            .fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack {
                Button("Open DevDeck") { open(nil) }.keyboardShortcut("o")
                Spacer()
                Button("Reload") { store.reload() }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .controlSize(.small)
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .frame(width: 320)
    }

    private func open(_ id: String?) {
        if let id { store.selectedActionID = id }
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}

private struct MenuViewRow: View {
    @EnvironmentObject private var store: ActionStore
    let view: ViewSpec
    let open: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            Button(action: open) {
                HStack(spacing: 7) {
                    Text(view.shortTitle).foregroundStyle(Theme.ink)
                    Spacer(minLength: 4)
                    ForEach(store.members(view)) { m in
                        StatusGlyph(kind: store.kind(m.id), size: 7).help("\(m.name): \(store.badgeTitle(m))")
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            ViewPlayButton(view: view)
        }
        .padding(.horizontal, 12).frame(height: 26)
    }
}

private struct MenuActionRow: View {
    @EnvironmentObject private var store: ActionStore
    let action: ActionDef
    let open: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            Button(action: open) {
                HStack(spacing: 7) {
                    Text(action.name).foregroundStyle(Theme.ink)
                    Spacer(minLength: 4)
                    if action.manifest.status != nil {
                        StatusGlyph(kind: store.kind(action.id), size: 7).help(store.probes[action.id]?.detail ?? "")
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            RowPlayButton(action: action)
        }
        .padding(.horizontal, 12).frame(height: 26)
    }
}

extension View {
    /// `.help` + `.disabled`, but the tooltip still shows while disabled (macOS hides tooltips
    /// on disabled controls, so a clear overlay carries it then; clicks stay blocked).
    /// Don't use it on buttons inside a ControlGroup: the overlay becomes an extra blank segment.
    func tooltip(_ text: String, disabled: Bool) -> some View {
        self.help(text)
            .disabled(disabled)
            .overlay {
                if disabled { Color.clear.contentShape(Rectangle()).help(text) }
            }
    }
}


/// The gap between two panels, as a VS Code–style sash: hover shows a bar and the resize cursor, drag
/// changes the left panel's width (kept between `range`), double-click puts it back to `reset`.
struct PanelResizeHandle: View {
    @Binding var width: Double
    let gap: CGFloat
    let range: ClosedRange<Double>
    let reset: Double
    @State private var hover = false
    @State private var start: Double?
    @State private var pushed = false

    /// One push per pop, whatever order hover and drag end in.
    private func cursor(_ on: Bool) {
        if on, !pushed { NSCursor.resizeLeftRight.push(); pushed = true }
        if !on, pushed { NSCursor.pop(); pushed = false }
    }

    var body: some View {
        let active = hover || start != nil
        ZStack {
            Color.clear
            Capsule()
                .fill(start != nil ? Theme.accent : Theme.ink3)
                .frame(width: 3, height: start != nil ? 64 : 40)
                .opacity(active ? 1 : 0)
                .animation(.easeOut(duration: 0.12), value: active)
        }
        .frame(width: gap)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { h in
            hover = h
            cursor(h || start != nil)
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { v in
                    if start == nil { start = width }
                    width = min(max((start ?? width) + v.translation.width, range.lowerBound), range.upperBound)
                }
                .onEnded { _ in
                    start = nil
                    cursor(hover)
                }
        )
        .onTapGesture(count: 2) { withAnimation(.easeOut(duration: 0.15)) { width = reset } }
        .help("Drag to resize the sidebar · double-click to reset")
    }
}
