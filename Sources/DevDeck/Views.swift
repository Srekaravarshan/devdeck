import AppKit
import SwiftUI

// MARK: - Main window

struct MainView: View {
    @EnvironmentObject private var store: ActionStore

    var body: some View {
        NavigationSplitView {
            SidebarView()
        } detail: {
            detail
                // All page text can be selected and copied; clickable rows opt out (`.textSelection(.disabled)`).
                .textSelection(.enabled)
        }
        .toolbar {
            ToolbarItemGroup {
                Button { store.reload() } label: { Label("Reload", systemImage: "arrow.triangle.2.circlepath") }
                    .help("Reload action.json / views.json (⌘R)")
                // Open Actions Folder lives in the File menu (⇧⌘O), not here.
            }
        }
        .background(shortcuts)
        .onAppear {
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

    /// ⌘0 Overview, ⌘1…⌘9 sidebar items.
    private var shortcuts: some View {
        let order = store.sidebarOrder
        return Group {
            Button("") { store.selectedActionID = ActionStore.overviewID }.keyboardShortcut("0", modifiers: .command)
            ForEach(0..<min(order.count, 9), id: \.self) { i in
                Button("") { store.selectedActionID = order[i] }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
            }
        }
        .opacity(0).allowsHitTesting(false)
    }
}

/// Debug snapshots can't render the sidebar's vibrancy; paint it solid when DEVDECK_SNAPSHOT is set.
struct SnapshotOpaqueBackground: ViewModifier {
    func body(content: Content) -> some View {
        if ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT"] != nil {
            content.scrollContentBackground(.hidden).background(Color(nsColor: .windowBackgroundColor))
        } else {
            content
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
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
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
