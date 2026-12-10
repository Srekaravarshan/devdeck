import SwiftUI

extension ActionStore {
    /// One entry per service (not per checkout): the checkout it's up in, else the first one.
    var services: [ActionDef] {
        var seen: [String: Int] = [:]
        var result: [ActionDef] = []
        for a in actions where a.command("start") != nil && a.manifest.status != nil && a.manifest.group != "Tools" {
            if let i = seen[a.baseID] {
                let current = kind(result[i].id)
                let candidate = kind(a.id)
                if !(current.isUp || current == .error) && (candidate.isUp || candidate == .error) { result[i] = a }
            } else {
                seen[a.baseID] = result.count
                result.append(a)
            }
        }
        return result
    }

    var tools: [ActionDef] { standalone.filter { $0.manifest.group == "Tools" } }

    var serviceSummary: (running: Int, attention: Int, stopped: Int) {
        let kinds = services.map { kind($0.id) }
        return (kinds.filter { $0 == .running }.count,
                kinds.filter { $0 == .partial || $0 == .error }.count,
                kinds.filter { $0 == .stopped }.count)
    }

    /// Sidebar item that shows this action (its checkout, or itself).
    func ownerID(_ action: ActionDef) -> String { action.viewID ?? action.id }

    func checkoutTitle(_ action: ActionDef) -> String? { action.viewID.flatMap { view($0) }?.shortTitle }

    func open(_ action: ActionDef, showLog: Bool = false) {
        selectedActionID = ownerID(action)
        if showLog { ServiceRow.showLog(self, ownerID: ownerID(action), action: action) }
    }
}

struct OverviewView: View {
    @EnvironmentObject private var store: ActionStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                attention
                servicesTable
                tasks
                toolsSection
            }
            .padding(.horizontal, 28).padding(.vertical, 24)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar {
            ToolbarItem(placement: .primaryAction) { startStopAll }
        }
    }

    /// Start All / Stop All (the dev-services action), in the top bar.
    @ViewBuilder private var startStopAll: some View {
        if let dev = store.actions.first(where: { $0.baseID == "dev-services" }) {
            HStack(spacing: 8) {
                    if dev.command("start") != nil {
                        Button { store.trigger(actionID: dev.id, commandID: "start") } label: {
                            Label { Text("Start All") } icon: { busyIcon(dev, "start", "play.fill") }
                        }
                    }
                    if dev.command("stop") != nil {
                        Button { store.trigger(actionID: dev.id, commandID: "stop") } label: {
                            Label { Text("Stop All") } icon: { busyIcon(dev, "stop", "stop.fill") }
                        }
                    }
                }
                .labelStyle(.titleAndIcon)
                .disabled(store.isBusy(dev.id) || !store.envReady)
        }
    }

    @ViewBuilder private func busyIcon(_ action: ActionDef, _ command: String, _ image: String) -> some View {
        if store.workingCommand(action.id) == command { ProgressView().controlSize(.small) } else { Image(systemName: image) }
    }

    // MARK: Needs attention

    @ViewBuilder private var attention: some View {
        let items = store.services.filter { [.partial, .error].contains(store.kind($0.id)) }
        if !items.isEmpty {
            section("Needs attention", trailing: "\(items.count) item\(items.count == 1 ? "" : "s")") {
                VStack(spacing: 8) {
                    ForEach(items) { action in AttentionRow(action: action) }
                }
            }
        }
    }

    // MARK: All services

    private var servicesTable: some View {
        section("All services", trailing: "Click a row to open its checkout") {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text("Service").frame(width: 380, alignment: .leading)
                    Text("Running from").frame(maxWidth: .infinity, alignment: .leading)
                    Text("").frame(width: 56)
                }
                .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.ink2)
                .padding(.horizontal, 12).frame(height: 30)
                ForEach(store.services) { action in
                    Divider()
                    ServiceTableRow(action: action)
                }
            }
            .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)))
        }
    }

    // MARK: Tasks

    @ViewBuilder private var tasks: some View {
        let runs = store.actions.flatMap { store.taskRuns($0.id) }
            .sorted { ($0.state.isRunning ? 1 : 0, $0.startedAt) > ($1.state.isRunning ? 1 : 0, $1.startedAt) }
            .prefix(6)
        if !runs.isEmpty {
            section("Tasks", trailing: "Recent one-off commands") {
                VStack(spacing: 0) {
                    ForEach(Array(runs.enumerated()), id: \.element.id) { index, run in
                        if index > 0 { Divider() }
                        OverviewTaskRow(run: run)
                    }
                }
                .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)))
            }
        }
    }

    // MARK: Tools

    @ViewBuilder private var toolsSection: some View {
        let tools = store.tools.filter { $0.baseID != "dev-services" }
        if !tools.isEmpty {
            section("Tools", trailing: nil) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 12)], alignment: .leading, spacing: 12) {
                    ForEach(tools) { ToolTile(action: $0) }
                }
            }
        }
    }

    private func section(_ title: String, trailing: String?, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                if let trailing { Text(trailing).font(.system(size: 11)).foregroundStyle(Theme.ink2) }
            }
            content()
        }
    }
}

private struct AttentionRow: View {
    @EnvironmentObject private var store: ActionStore
    let action: ActionDef

    var body: some View {
        let kind = store.kind(action.id)
        let detail = store.probes[action.id]?.detail ?? ""
        HStack(spacing: 10) {
            StatusGlyph(kind: kind, size: 9)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(action.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                    if let co = store.checkoutTitle(action) { Text("· \(co)").font(.system(size: 12)).foregroundStyle(Theme.ink2) }
                }
                Text(kind == .partial ? ActionStore.reason(detail) : (detail.isEmpty ? "Status check failed" : detail))
                    .font(.system(size: 12)).foregroundStyle(kind.tag.ink).lineLimit(2)
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                ForEach(["fetch-aws", "aws"], id: \.self) { id in
                    if kind == .partial, let c = action.command(id) {
                        Button(c.title + (c.input != nil ? "…" : "")) { store.trigger(actionID: action.id, commandID: id) }
                    }
                }
                Button("Show Log") { store.open(action, showLog: true) }
                if action.command("restart") != nil {
                    Button("Restart") { store.trigger(actionID: action.id, commandID: "restart") }
                }
            }
            .controlSize(.small)
            .disabled(store.isBusy(action.id) || !store.envReady)
        }
        .padding(10)
        .background(kind.tag.fill, in: .rect(cornerRadius: 6))
    }
}

private struct ServiceTableRow: View {
    @EnvironmentObject private var store: ActionStore
    let action: ActionDef
    @State private var hovering = false

    var body: some View {
        let kind = store.kind(action.id)
        let contexts = store.actions.filter { $0.baseID == action.baseID && $0.viewID != nil }
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: action.manifest.icon ?? "terminal").foregroundStyle(Theme.ink2).frame(width: 16)
                Text(action.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                if let repo = action.repoPath { GitStatusBadge(path: repo) }
                // Up/down is the play/stop button; only warnings and errors get a badge.
                if kind == .partial || kind == .error {
                    StatusBadge(kind: kind, title: store.badgeTitle(action), help: store.probes[action.id]?.detail ?? "")
                }
            }
            .frame(width: 380, alignment: .leading)
            HStack(spacing: 4) {
                if contexts.isEmpty {
                    Text("—").foregroundStyle(Theme.ink3)
                } else {
                    ForEach(contexts) { c in
                        let here = store.kind(c.id).isUp
                        Text(store.checkoutTitle(c) ?? "")
                            .font(.system(size: 11, weight: here ? .semibold : .regular))
                            .foregroundStyle(here ? Theme.ink : Theme.ink3)
                            .padding(.horizontal, 6).frame(height: 18)
                            .background(here ? Theme.fill : .clear, in: .rect(cornerRadius: 4))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            RowPlayButton(action: action).frame(width: 56, alignment: .trailing)
        }
        .padding(.horizontal, 12).frame(height: 40)
        .background(hovering ? Theme.fill.opacity(0.5) : .clear)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .textSelection(.disabled)   // selectable text would swallow the row's click
        .onTapGesture { store.open(action) }
    }
}

private struct OverviewTaskRow: View {
    @EnvironmentObject private var store: ActionStore
    @ObservedObject var run: CommandRun

    var body: some View {
        let action = store.action(run.actionID)
        HStack(spacing: 10) {
            Group {
                switch run.state {
                case .running: ProgressView().controlSize(.mini)
                case .succeeded: Image(systemName: "checkmark").foregroundStyle(Tag.green.ink)
                case .failed: Image(systemName: "xmark").foregroundStyle(Tag.red.ink)
                case .cancelled: Image(systemName: "slash.circle").foregroundStyle(Theme.ink2)
                }
            }
            .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(run.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text([action?.name, action.flatMap { store.checkoutTitle($0) }].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 11)).foregroundStyle(Theme.ink2)
            }
            Spacer()
            switch run.state {
            case .running: Text(run.startedAt, style: .timer).monospacedDigit()
            case .succeeded: Text("Succeeded · \(run.endedAt?.clock ?? "")")
            case .failed(let code): Text("Failed · exit \(code) · \(run.endedAt?.clock ?? "")")
            case .cancelled: Text("Cancelled")
            }
            if run.state.isRunning {
                Button("Cancel") { store.cancel(run) }.controlSize(.small)
            }
            Button("Output") {
                if let action {
                    store.selectedActionID = store.ownerID(action)
                    store.dismissedRuns.remove(run.id)
                    store.logTabs[store.ownerID(action)] = .run(run.id)
                }
            }
            .controlSize(.small)
        }
        .font(.system(size: 11)).foregroundStyle(Theme.ink2)
        .padding(.horizontal, 12).frame(height: 44)
    }
}

private struct ToolTile: View {
    @EnvironmentObject private var store: ActionStore
    let action: ActionDef

    var body: some View {
        let primary = action.manifest.commands.filter { $0.more != true }.prefix(2)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: action.manifest.icon ?? "terminal").foregroundStyle(Theme.ink2)
                Text(action.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                Spacer()
                if action.manifest.status != nil { StatusGlyph(kind: store.kind(action.id), size: 8) }
            }
            Text(statusText).font(.system(size: 12)).foregroundStyle(Theme.ink2).lineLimit(1)
            HStack(spacing: 6) {
                ForEach(Array(primary), id: \.id) { c in
                    Button(c.title.components(separatedBy: " (").first ?? c.title) {
                        store.trigger(actionID: action.id, commandID: c.id)
                    }
                }
                Spacer()
                Button { store.open(action) } label: { Image(systemName: "arrow.right") }
                    .buttonStyle(.borderless).help("Open \(action.name)")
            }
            .controlSize(.small)
            .disabled(store.isBusy(action.id) || !store.envReady)
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)))
    }

    private var statusText: String {
        if let busy = store.busyTitle(action.id) { return busy }
        if let detail = store.probes[action.id]?.detail, !detail.isEmpty { return detail }
        if let last = store.latestRun(action.id) {
            return "\(last.title) · \(last.endedAt?.clock ?? last.startedAt.clock)"
        }
        return action.manifest.status == nil ? "Not run this session" : "Checking…"
    }
}
