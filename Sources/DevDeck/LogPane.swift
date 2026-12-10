import AppKit
import SwiftUI

/// One log pane for the whole checkout: a tab per service plus a closable tab per task run.
struct LogPane: View {
    @EnvironmentObject private var store: ActionStore
    let ownerID: String
    let members: [ActionDef]

    @State private var pickedRun: [String: UUID] = [:]   // service tab → run chosen in the picker
    @State private var follow = true
    @State private var filter = ""
    @State private var clearedThrough: [UUID: Int] = [:]
    @FocusState private var filterFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if tab == .none {
                EmptyView()
            } else if let run = displayedRun {
                LogLines(run: run, follow: $follow, filter: filter, clearedThrough: clearedThrough[run.id] ?? -1)
                Divider()
                LogFooter(run: run, follow: follow)
            } else {
                placeholder
            }
        }
        .background(Theme.log)
        .background(shortcuts)
        .onChange(of: store.logTabs[ownerID]) { _, _ in follow = true }
    }

    // MARK: Tabs

    private var tab: LogTab {
        if let t = store.logTabs[ownerID], tabs.contains(t) { return t }
        return .none   // hidden until a tab or Log is clicked
    }

    private var taskRuns: [CommandRun] {
        members.flatMap { store.taskRuns($0.id) }
            .filter { !store.dismissedRuns.contains($0.id) }
            .sorted { $0.startedAt < $1.startedAt }
    }

    private var tabs: [LogTab] { members.map { .service($0.id) } + taskRuns.map { .run($0.id) } }

    private var serviceAction: ActionDef? {
        if case .service(let id) = tab { return members.first { $0.id == id } }
        return nil
    }

    private var displayedRun: CommandRun? {
        switch tab {
        case .service(let id):
            let runs = store.serviceRuns(id)
            if let picked = pickedRun[id], let run = runs.first(where: { $0.id == picked }) { return run }
            return store.follower(id) ?? runs.first
        case .run(let runID):
            return members.lazy.compactMap { store.runs[$0.id]?.first { $0.id == runID } }.first
        case .none:
            return nil
        }
    }

    /// "app-v1 client" + "app-v1 server" → "client", "server".
    private func shortName(_ action: ActionDef) -> String {
        let firsts = Set(members.map { $0.name.split(separator: " ").first.map(String.init) ?? "" })
        let words = action.name.split(separator: " ")
        return members.count > 1 && firsts.count == 1 && words.count > 1 ? words.dropFirst().joined(separator: " ") : action.name
    }

    private var toolbar: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(members) { member in
                        TabButton(title: shortName(member), selected: tab == .service(member.id),
                                  running: false, kind: store.kind(member.id), hasProbe: member.manifest.status != nil,
                                  onClose: nil) {
                            store.logTabs[ownerID] = tab == .service(member.id) ? LogTab.none : .service(member.id)
                        }
                    }
                    ForEach(taskRuns) { run in
                        TaskTabButton(run: run, selected: tab == .run(run.id)) {
                            store.logTabs[ownerID] = tab == .run(run.id) ? LogTab.none : .run(run.id)
                        } onClose: {
                            store.dismissedRuns.insert(run.id)
                            if tab == .run(run.id) {
                                store.logTabs[ownerID] = members.first { $0.id == run.actionID }.map { .service($0.id) }
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 6)
            if tab == .none {
                Text("Log hidden · click a tab to show it").font(.system(size: 11)).foregroundStyle(Theme.ink3)
            } else {
                logControls
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 38)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder private var logControls: some View {
            if let action = serviceAction {
                runPicker(action)
            }
            TextField("Filter", text: $filter)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .frame(width: 130)
                .focused($filterFocused)
            Toggle(isOn: $follow) { Label("Follow", systemImage: "arrow.down.to.line").font(.system(size: 12)) }
                .toggleStyle(.button)
                .controlSize(.small)
                .help("Auto-scroll to new lines (⌥⌘F)")
            IconButton(systemImage: "doc.on.doc", help: "Copy log") { copy() }
            IconButton(systemImage: "eraser", help: "Clear view (⌘K) — the run keeps its output") {
                if let run = displayedRun { clearedThrough[run.id] = run.lines.last?.id ?? -1 }
            }
    }

    @ViewBuilder private func runPicker(_ action: ActionDef) -> some View {
        let runs = Array(store.serviceRuns(action.id).prefix(5))
        if runs.count > 1, let shown = displayedRun {
            Menu {
                ForEach(runs) { run in
                    Button {
                        pickedRun[action.id] = run.id
                    } label: {
                        Text("\(run.title) · \(run.startedAt.formatted(date: .omitted, time: .standard))"
                             + (run.state.isRunning ? "  ●" : ""))
                    }
                }
            } label: {
                Text("\(shown.title) · \(shown.startedAt.formatted(date: .omitted, time: .standard))").font(.system(size: 12))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Last runs of this service")
        }
    }

    private var placeholder: some View {
        VStack(spacing: 10) {
            Text("No output yet").foregroundStyle(Theme.ink2)
            if let action = serviceAction, action.command("logs") != nil {
                Button("Show Log") { ServiceRow.showLog(store, ownerID: ownerID, action: action) }
                    .disabled(!store.envReady)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var shortcuts: some View {
        Group {
            Button("") { follow.toggle() }.keyboardShortcut("f", modifiers: [.command, .option])
            Button("") { filterFocused = true }.keyboardShortcut("f", modifiers: .command)
            Button("") { if let run = displayedRun { clearedThrough[run.id] = run.lines.last?.id ?? -1 } }
                .keyboardShortcut("k", modifiers: [.command, .shift])
        }
        .opacity(0).allowsHitTesting(false)
    }

    private func copy() {
        guard let run = displayedRun else { return }
        let cleared = clearedThrough[run.id] ?? -1
        let lines = run.lines.filter { $0.id > cleared && (filter.isEmpty || $0.text.localizedCaseInsensitiveContains(filter)) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.map(\.text).joined(separator: "\n"), forType: .string)
    }
}

struct TabButton: View {
    let title: String
    let selected: Bool
    let running: Bool
    let kind: ProbeResult.Kind
    let hasProbe: Bool
    let onClose: (() -> Void)?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if hasProbe { StatusGlyph(kind: kind, size: 7) }
                Text(title).font(.system(size: 13)).lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
            .overlay(alignment: .bottom) {
                Rectangle().fill(selected ? Theme.ink : .clear).frame(height: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(selected ? Theme.ink : Theme.ink2)
    }
}

struct TaskTabButton: View {
    @ObservedObject var run: CommandRun
    let selected: Bool
    let action: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: action) {
                HStack(spacing: 6) {
                    switch run.state {
                    case .running: ProgressView().controlSize(.mini)
                    case .succeeded: Image(systemName: "checkmark").foregroundStyle(Tag.green.ink)
                    case .failed: Image(systemName: "xmark").foregroundStyle(Tag.red.ink)
                    case .cancelled: Image(systemName: "slash.circle")
                    }
                    Text(shortTitle).font(.system(size: 13)).lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(run.title)
            Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)) }
                .buttonStyle(.plain)
                .help(run.state.isRunning ? "Close tab (the task keeps running)" : "Close tab")
        }
        .padding(.horizontal, 10)
        .frame(height: 38)
        .overlay(alignment: .bottom) { Rectangle().fill(selected ? Theme.ink : .clear).frame(height: 2) }
        .foregroundStyle(selected ? Theme.ink : Theme.ink2)
    }

    /// "Install server deps (make install-server)" → "Install server deps".
    private var shortTitle: String {
        run.title.components(separatedBy: " (").first ?? run.title
    }
}

struct LogLines: View {
    @ObservedObject var run: CommandRun
    @Binding var follow: Bool
    let filter: String
    let clearedThrough: Int

    var body: some View {
        let lines = run.lines.filter { $0.id > clearedThrough && (filter.isEmpty || $0.text.localizedCaseInsensitiveContains(filter)) }
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { line in
                        Text(line.text.isEmpty ? " " : line.text)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(line.isError ? Theme.stderr : (line.text.hasPrefix("▸") ? Theme.ink2 : Theme.ink))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(line.id)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .textSelection(.enabled)
            }
            .onChange(of: run.lines.last?.id) { _, last in
                if follow, let last { proxy.scrollTo(last, anchor: .bottom) }
            }
            .onChange(of: follow) { _, on in
                if on, let last = lines.last?.id { proxy.scrollTo(last, anchor: .bottom) }
            }
            .onAppear { if let last = lines.last?.id { proxy.scrollTo(last, anchor: .bottom) } }
            .overlay(alignment: .bottom) {
                if !follow && run.state.isRunning {
                    Button { follow = true } label: {
                        Label("Jump to live", systemImage: "arrow.down").font(.system(size: 12))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .padding(.bottom, 10)
                }
            }
        }
    }
}

struct LogFooter: View {
    @ObservedObject var run: CommandRun
    let follow: Bool

    var body: some View {
        HStack(spacing: 10) {
            RunStateLabel(state: run.state)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text("\(run.title) · \(run.startedAt.formatted(date: .omitted, time: .standard)) · \(elapsed(run.startedAt, run.endedAt ?? context.date))")
            }
            Spacer()
            Text(run.state.isRunning ? (follow ? "Following · \(run.lines.count) lines" : "Paused · \(run.lines.count) lines")
                                     : "\(run.lines.count) lines")
            if run.isFollower && run.state.isRunning {
                Text("Stopping the follow leaves the service running")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(Theme.ink2)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
