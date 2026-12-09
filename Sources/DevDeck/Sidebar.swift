import AppKit
import SwiftUI

/// Overview, then checkouts under their group heading (app-v1 › main / worktree2), then standalone
/// actions under theirs (Services, Tools).
struct SidebarView: View {
    @EnvironmentObject private var store: ActionStore

    var body: some View {
        // A ticket page has no sidebar row: show "My work" selected, or the List moves the selection itself.
        let selection = Binding<String?>(
            get: { store.selectedActionID.flatMap { HatchNav.ticketKey($0) != nil ? HatchNav.home : $0 } },
            set: { newValue in
                // The List also "selects" on its own when rows change around the selection (NSTableView
                // keeps the row index). Only take changes that come from a click or a key press.
                let type = NSApp.currentEvent?.type
                guard [.leftMouseDown, .leftMouseUp, .keyDown, .rightMouseDown].contains(type) else { return }
                if newValue != nil || store.selectedActionID.flatMap(HatchNav.ticketKey) == nil { store.selectedActionID = newValue }
            })
        List(selection: selection) {
            OverviewRow().tag(ActionStore.overviewID)
            let sections = store.sidebarSections
            let toolsAt = sections.firstIndex { $0.title == "Tools" } ?? sections.count
            ForEach(sections[..<toolsAt], id: \.title) { section(_: $0) }
            HatchSidebarSection()   // between Services and Tools
            ForEach(sections[toolsAt...], id: \.title) { section(_: $0) }
            HatchRunningSection()
            if !store.loadErrors.isEmpty {
                Section("Problems") {
                    ForEach(store.loadErrors) { ErrorRow(err: $0) }
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 220, ideal: 248, max: 300)
        .modifier(SnapshotOpaqueBackground())
        .safeAreaInset(edge: .bottom) { SidebarFooter() }
    }

    private func section(_ section: SidebarSection) -> some View {
        Section(section.title) {
            ForEach(section.items) { item in
                switch item {
                case .view(let view): ViewRow(view: view).tag(view.id)
                case .action(let action): ActionRow(action: action).tag(action.id)
                }
            }
        }
    }
}

enum SidebarItem: Identifiable {
    case view(ViewSpec), action(ActionDef)
    var id: String {
        switch self {
        case .view(let v): v.id
        case .action(let a): a.id
        }
    }
}

struct SidebarSection {
    let title: String
    var items: [SidebarItem]
}

extension ActionStore {
    var sidebarSections: [SidebarSection] {
        var sections: [SidebarSection] = []
        func add(_ title: String, _ item: SidebarItem) {
            if let i = sections.firstIndex(where: { $0.title == title }) { sections[i].items.append(item) }
            else { sections.append(SidebarSection(title: title, items: [item])) }
        }
        for v in views { add(v.sidebarGroup, .view(v)) }
        for a in standalone where a.manifest.sidebar != false { add(a.manifest.group ?? "Actions", .action(a)) }
        return sections
    }

    /// Sidebar items in order, for ⌘1…⌘9.
    var sidebarOrder: [String] { sidebarSections.flatMap { $0.items.map(\.id) } }
}

private struct OverviewRow: View {
    @EnvironmentObject private var store: ActionStore

    var body: some View {
        let s = store.serviceSummary
        HStack(spacing: 8) {
            Image(systemName: "square.grid.2x2").frame(width: 18).foregroundStyle(Theme.ink2)
            Text("Overview")
            Spacer()
            Group {
                if s.running > 0 {
                    HStack(spacing: 3) { StatusGlyph(kind: .running, size: 7); Text("\(s.running)") }
                        .help("\(s.running) running")
                }
                if s.attention > 0 {
                    HStack(spacing: 3) { StatusGlyph(kind: .partial, size: 7); Text("\(s.attention)") }
                        .help("\(s.attention) need attention")
                }
            }
            .font(.system(size: 11)).foregroundStyle(Theme.ink2)
        }
    }
}

/// A checkout (e.g. app-v1 › worktree2): a glyph per service, one ▶ / ■ for all of them.
private struct ViewRow: View {
    @EnvironmentObject private var store: ActionStore
    let view: ViewSpec

    var body: some View {
        let members = store.members(view)
        HStack(spacing: 7) {
            Image(systemName: view.icon ?? "square.split.1x2").frame(width: 18).foregroundStyle(Theme.ink2)
            Text(view.shortTitle).lineLimit(1)
            Spacer(minLength: 4)
            HStack(spacing: 3) {
                ForEach(members) { m in
                    StatusGlyph(kind: store.kind(m.id), size: 7)
                        .help("\(m.name): \(store.badgeTitle(m))")
                }
            }
            ViewPlayButton(view: view)
        }
    }
}

struct ViewPlayButton: View {
    @EnvironmentObject private var store: ActionStore
    let view: ViewSpec

    var body: some View {
        let members = store.members(view)
        let allUp = store.viewAllUp(view)
        let blocked = allUp ? nil : store.viewBlockedReason(view)
        if members.contains(where: { store.isBusy($0.id) }) {
            ProgressView().controlSize(.small).frame(width: 22)
        } else {
            IconButton(systemImage: allUp ? "stop.fill" : "play.fill",
                       help: blocked ?? (allUp ? "Stop \(view.title)" : "Start \(view.title)"),
                       tint: allUp ? Theme.red : Theme.ink2,
                       disabled: !store.envReady || blocked != nil) {
                allUp ? store.stopView(view) : store.startView(view)
            }
        }
    }
}

private struct ActionRow: View {
    @EnvironmentObject private var store: ActionStore
    let action: ActionDef

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: action.manifest.icon ?? "terminal").frame(width: 18).foregroundStyle(Theme.ink2)
            Text(action.name).lineLimit(1)
            Spacer(minLength: 4)
            if action.manifest.status != nil {
                if store.kind(action.id) == .partial, action.command("start") == nil {
                    // Tools report counts ("3 removable") rather than a state.
                    Text(store.probes[action.id]?.detail.components(separatedBy: " ").first ?? "")
                        .font(.system(size: 11)).foregroundStyle(Theme.ink2)
                        .padding(.horizontal, 5).frame(height: 16)
                        .background(Theme.fill, in: .rect(cornerRadius: 8))
                        .help(store.probes[action.id]?.detail ?? "")
                } else {
                    StatusGlyph(kind: store.kind(action.id), size: 7).help(store.badgeTitle(action))
                }
            }
            RowPlayButton(action: action)
        }
    }
}

/// Play (or stop, when the status probe says it's up) right on the sidebar row.
struct RowPlayButton: View {
    @EnvironmentObject private var store: ActionStore
    let action: ActionDef

    var body: some View {
        if store.isBusy(action.id) {
            ProgressView().controlSize(.small).frame(width: 22)
        } else if action.command("start") != nil, action.command("stop") != nil {
            let stop = store.showsStop(action)
            let blocked = store.blockedStartReason(action)
            IconButton(systemImage: stop ? "stop.fill" : "play.fill",
                       help: blocked ?? (stop ? "Stop \(action.name)" : "Start \(action.name)"),
                       tint: stop ? Theme.red : Theme.ink2,
                       disabled: !store.envReady || blocked != nil) {
                store.quickToggle(action)
            }
        }
    }
}

struct ErrorRow: View {
    let err: LoadError
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text((err.path as NSString).lastPathComponent == "action.json"
                 ? ((err.path as NSString).deletingLastPathComponent as NSString).lastPathComponent
                 : err.path)
                .font(.callout.bold())
            Text(err.message).font(.caption).foregroundStyle(Tag.red.ink)
        }
    }
}

struct SidebarFooter: View {
    @EnvironmentObject private var store: ActionStore

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider()
            HStack(spacing: 6) {
                StatusGlyph(kind: store.envReady ? (ShellEnvironment.shared.captureError == nil ? .running : .partial) : .unknown, size: 7)
                Text(store.envReady
                     ? (ShellEnvironment.shared.captureError ?? "Login shell env loaded")
                     : "Loading login shell env…")
                    .lineLimit(2)
            }
            ForEach(HotKeyCenter.shared.failures, id: \.self) { msg in
                Text(msg).foregroundStyle(Tag.orange.ink)
            }
        }
        .font(.system(size: 11)).foregroundStyle(Theme.ink2)
        .padding(.horizontal, 12).padding(.bottom, 8)
    }
}
