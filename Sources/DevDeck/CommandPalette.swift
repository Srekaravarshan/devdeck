import SwiftUI

/// ⌘K: jump to any page, ticket or service, or run a service command by name.
struct CommandPalette: View {
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore
    @ObservedObject private var desk = DeskStore.shared
    @ObservedObject private var plate = PlateStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool

    struct Item: Identifiable {
        enum Kind: String { case page = "Pages", ticket = "Tickets", service = "Services", action = "Actions" }
        var id: String
        var kind: Kind
        var title: String
        var detail: String = ""
        var icon: String
        var run: () -> Void
    }

    var body: some View {
        let items = results()
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.ink3)
                TextField("Search pages, tickets, services and actions", text: $query)
                    .textFieldStyle(.plain).font(.system(size: 15)).focused($focused)
                    .onSubmit { pick(items) }
                    .onKeyPress(.downArrow) { index = min(index + 1, max(items.count - 1, 0)); return .handled }
                    .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                    .onKeyPress(.escape) { dismiss(); return .handled }
            }
            .padding(.horizontal, Space.l).frame(height: 48)
            Rectangle().fill(Theme.sep).frame(height: 1)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if items.isEmpty {
                            Text("No matches").font(.dsSmall).foregroundStyle(Theme.ink3).padding(Space.l)
                        }
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                            if i == 0 || items[i - 1].kind != item.kind {
                                Text(item.kind.rawValue).font(.dsCaption.weight(.semibold)).foregroundStyle(Theme.ink3)
                                    .padding(.horizontal, Space.l).padding(.top, Space.s).padding(.bottom, 2)
                            }
                            Button { index = i; pick(items) } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: item.icon).frame(width: 16).foregroundStyle(Theme.ink2)
                                    Text(item.title).font(.dsBody).foregroundStyle(Theme.ink).lineLimit(1)
                                    Text(item.detail).font(.dsSmall).foregroundStyle(Theme.ink3).lineLimit(1)
                                    Spacer()
                                    if i == index { Text("⏎").font(.dsCaption).foregroundStyle(Theme.ink3) }
                                }
                                .padding(.horizontal, Space.l).frame(height: 32)
                                .background(i == index ? Theme.sel : .clear)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).id(item.id)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onChange(of: index) { _, i in if i < items.count { proxy.scrollTo(items[i].id) } }
            }
            .frame(height: 360)
        }
        .frame(width: 600)
        .background(Theme.menu)
        .onAppear { focused = true }
        .onChange(of: query) { _, _ in index = 0 }
    }

    private func pick(_ items: [Item]) {
        guard index < items.count else { return }
        let item = items[index]
        dismiss()
        DispatchQueue.main.async { item.run() }
    }

    private func go(_ id: String) -> () -> Void { { store.selectedActionID = id } }

    private func all() -> [Item] {
        var out: [Item] = []
        let pages: [(String, String, String)] = [
            (HelperNav.log, "Daily log", "list.bullet.clipboard"), (AreaNav.jobs, "Jobs", "gearshape.2"), (AreaNav.notifications, "Notifications", "bell"),
            (ActionStore.overviewID, "Services overview", "square.grid.2x2"),
            (HelperNav.colour, "Colour picker & converter", "eyedropper.halffull"),
            (AreaNav.plate, "My plate", "rectangle.split.3x1"), (DeskNav.bugs, "Bug pool", "tray.and.arrow.down"),
            (DeskNav.flow, "Flow (tickets by phase)", "chart.bar.doc.horizontal"), (HelperNav.setup, "Setup & connections", "powerplug"), (DeskNav.backlog, "Backlog", "tray.full"), (AreaNav.done, "Done this month", "checkmark.circle"),
            (HatchNav.home, "My work", "tray"), (DeskNav.releases, "Releases", "flag"),
            (DeskNav.work, "Work items", "square.stack.3d.up"), (DeskNav.todos, "Todos", "checklist"),
        ]
        out += pages.map { Item(id: "p:" + $0.0, kind: .page, title: $0.1, icon: $0.2, run: go($0.0)) }
        out += desk.upcomingReleases.map { r in Item(id: "p:r:" + r.id, kind: .page, title: r.name ?? r.id, detail: "release", icon: "flag.checkered", run: go(DeskNav.release(r.id))) }

        var seen = Set<String>()
        for e in plate.open where seen.insert(e.key).inserted {
            out.append(Item(id: "t:" + e.key, kind: .ticket, title: ticketTitle(e.key), detail: "\(e.key) · \(e.stage.label)", icon: "tray.full", run: go(AreaNav.item(e.key))))
        }
        for t in hatch.tickets where seen.insert(t.key).inserted {
            out.append(Item(id: "t:" + t.key, kind: .ticket, title: ticketTitle(t.key), detail: [t.key, t.branch].compactMap { $0 }.joined(separator: " · "), icon: "arrow.triangle.branch", run: go(HatchNav.ticket(t.key))))
        }
        for b in desk.pool(triage: plate.triage) where seen.insert(b.key).inserted {
            out.append(Item(id: "t:" + b.key, kind: .ticket, title: b.title, detail: b.key, icon: "ladybug", run: go(DeskNav.bugs)))
        }

        for a in store.actions {
            let ctx = a.viewID.flatMap { store.view($0)?.title }
            let name = ctx.map { "\($0) · \(a.name)" } ?? a.name
            let page = a.viewID ?? a.id
            out.append(Item(id: "s:" + a.id, kind: .service, title: name, icon: a.manifest.icon ?? "server.rack", run: go(page)))
            for c in a.manifest.commands {
                let run: () -> Void = c.confirm == nil
                    ? { store.trigger(actionID: a.id, commandID: c.id) }
                    : go(page)    // commands that ask first: open the page, where the confirm lives
                out.append(Item(id: "a:\(a.id)/\(c.id)", kind: .action, title: "\(c.title) \(name)", detail: c.confirm == nil ? "" : "asks first",
                                icon: c.icon ?? "play", run: run))
            }
        }
        return out
    }

    private func results() -> [Item] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let items = all()
        guard !q.isEmpty else { return Array(items.filter { $0.kind == .page || $0.kind == .ticket }.prefix(40)) }
        let words = q.split(separator: " ").map(String.init)
        func score(_ i: Item) -> Int? {
            let hay = (i.title + " " + i.detail).lowercased()
            guard words.allSatisfy({ hay.contains($0) }) else { return nil }
            return i.title.lowercased().hasPrefix(q) ? 0 : (i.title.lowercased().contains(q) ? 1 : 2)
        }
        let order: [Item.Kind] = [.page, .ticket, .service, .action]
        return items.compactMap { i in score(i).map { (i, $0) } }
            .sorted { (order.firstIndex(of: $0.0.kind)!, $0.1) < (order.firstIndex(of: $1.0.kind)!, $1.1) }
            .prefix(60).map(\.0)
    }
}
