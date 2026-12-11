import SwiftUI

// Marks: the user's own coloured labels on Jira tickets (like a Slack canvas status column).
// Any number per ticket; typing a name that doesn't exist creates it. They live in the desk file
// (`markDefs` and `marks`), so Claude sessions can read and set them too. Every ticket table gets
// a Marks column (sortable), a Marks filter in its bar and a Marks submenu on right-click.

/// One mark: a name and a colour.
struct DeskMarkDef: Decodable, Hashable, Identifiable {
    var id: String
    var name: String
    var color: String?

    var tag: Tag { MarkColor(rawValue: color ?? "")?.tag ?? .grey }
}

/// The colours a mark can have, in the order the picker offers them.
enum MarkColor: String, CaseIterable, Identifiable {
    case grey, blue, green, yellow, orange, red, purple, pink
    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var tag: Tag {
        switch self {
        case .grey: .grey
        case .blue: .blue
        case .green: .green
        case .yellow: .yellow
        case .orange: .orange
        case .red: .red
        case .purple: .purple
        case .pink: .pink
        }
    }

    /// The colour for the next new mark: the least used one, so new marks don't all look alike.
    static func next(after defs: [DeskMarkDef]) -> MarkColor {
        let used = Dictionary(grouping: defs, by: { $0.color ?? "grey" }).mapValues(\.count)
        return allCases.dropFirst().min { (used[$0.rawValue] ?? 0) < (used[$1.rawValue] ?? 0) } ?? .blue
    }
}

/// A row of mark pills (read-only).
struct MarkPills: View {
    let marks: [DeskMarkDef]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(marks) { TagPill(text: $0.name, tag: $0.tag) }
        }
        .help(marks.map(\.name).joined(separator: ", "))
    }
}

/// The Marks cell: the ticket's pills; click to open the picker.
struct MarksCell: View {
    let key: String
    @ObservedObject private var desk = DeskStore.shared
    @State private var open = false

    var body: some View {
        let marks = desk.marks(of: key)
        Button { open = true } label: {
            Group {
                if marks.isEmpty {
                    Image(systemName: "plus.circle").foregroundStyle(Theme.ink3).help("Add a mark")
                } else {
                    MarkPills(marks: marks)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $open, arrowEdge: .bottom) { MarkPicker(keys: [key]) }
    }
}

/// Pick marks for one or more tickets: tick to add or remove, type to find or create, right-click a
/// mark to rename, recolour or delete it.
struct MarkPicker: View {
    let keys: [String]
    @ObservedObject private var desk = DeskStore.shared
    @State private var query = ""
    @State private var renaming: DeskMarkDef?
    @State private var newName = ""
    @State private var deleting: DeskMarkDef?

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        let defs = desk.markDefs
        let shown = trimmed.isEmpty ? defs : defs.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
        let canCreate = !trimmed.isEmpty && !defs.contains { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }
        VStack(alignment: .leading, spacing: 6) {
            TextField(defs.isEmpty ? "Type a mark name" : "Find or create a mark", text: $query)
                .textFieldStyle(.roundedBorder)
                .onSubmit { submit(shown: shown, canCreate: canCreate) }
            if keys.count > 1 {
                Text("\(keys.count) tickets").font(.dsSmall).foregroundStyle(Theme.ink3)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(shown) { def in row(def) }
                    if canCreate {
                        Button { create(trimmed) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "plus").frame(width: 14)
                                Text("Create")
                                TagPill(text: trimmed, tag: MarkColor.next(after: defs).tag)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 3).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if shown.isEmpty && !canCreate {
                        Text("No marks yet. Type a name to create one.").font(.dsSmall).foregroundStyle(Theme.ink3)
                    }
                }
            }
            .frame(maxHeight: 260)
            Text("Right-click a mark to rename, recolour or delete it.").font(.dsCaption).foregroundStyle(Theme.ink3)
        }
        .padding(10)
        .frame(width: 260)
        .alert("Rename mark", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") {
                let n = newName.trimmingCharacters(in: .whitespaces)
                if let r = renaming, !n.isEmpty { desk.updateMark(r.id, name: n) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .alert("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) { if let d = deleting { desk.deleteMark(d.id) }; deleting = nil }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: {
            Text("It comes off every ticket that has it.")
        }
    }

    /// on: every ticket has it · mixed: some do · off: none do.
    private func state(_ def: DeskMarkDef) -> (on: Bool, mixed: Bool) {
        let n = keys.filter { k in desk.marks(of: k).contains { $0.id == def.id } }.count
        return (n == keys.count && n > 0, n > 0 && n < keys.count)
    }

    private func row(_ def: DeskMarkDef) -> some View {
        let s = state(def)
        return Button { desk.setMark(def.id, on: !s.on, keys: keys) } label: {
            HStack(spacing: 6) {
                Image(systemName: s.on ? "checkmark.square.fill" : s.mixed ? "minus.square.fill" : "square")
                    .foregroundStyle(s.on || s.mixed ? Theme.ink : Theme.ink3).frame(width: 14)
                TagPill(text: def.name, tag: def.tag)
                Spacer()
            }
            .padding(.vertical, 3).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Menu("Colour") {
                ForEach(MarkColor.allCases) { c in
                    Button { desk.updateMark(def.id, color: c.rawValue) } label: {
                        if (def.color ?? "grey") == c.rawValue { Label(c.title, systemImage: "checkmark") } else { Text(c.title) }
                    }
                }
            }
            Button("Rename…") { newName = def.name; renaming = def }
            Divider()
            Button("Delete…", role: .destructive) { deleting = def }
        }
    }

    /// Return: create the typed mark, or toggle the only match.
    private func submit(shown: [DeskMarkDef], canCreate: Bool) {
        if canCreate { create(trimmed) } else if shown.count == 1, let d = shown.first { desk.setMark(d.id, on: !state(d).on, keys: keys); query = "" }
    }

    private func create(_ name: String) {
        if let id = desk.createMark(name: name, color: MarkColor.next(after: desk.markDefs).rawValue) {
            desk.setMark(id, on: true, keys: keys)
        }
        query = ""
    }
}

/// Right-click submenu for the selected tickets.
struct MarksMenu: View {
    let keys: [String]
    @ObservedObject private var desk = DeskStore.shared

    var body: some View {
        Menu("Marks") {
            ForEach(desk.markDefs) { def in
                let on = !keys.isEmpty && keys.allSatisfy { k in desk.marks(of: k).contains { $0.id == def.id } }
                Button { desk.setMark(def.id, on: !on, keys: keys) } label: {
                    if on { Label(def.name, systemImage: "checkmark") } else { Text(def.name) }
                }
            }
            if !desk.markDefs.isEmpty { Divider() }
            Text("Click a Marks cell to create a mark").foregroundStyle(Theme.ink3)
        }
        .disabled(keys.isEmpty)
    }
}

/// The filter bar's Marks menu. `selected` holds mark ids, plus "_none" for unmarked tickets.
struct MarksFilterMenu: View {
    @Binding var stored: String
    @ObservedObject private var desk = DeskStore.shared
    static let none = "_none"

    static func decode(_ s: String) -> Set<String> { Set(s.split(separator: ",").map(String.init)) }

    /// A ticket passes when nothing is selected, or it has any selected mark (or none, if "No mark" is selected).
    @MainActor static func matches(_ key: String, _ selected: Set<String>) -> Bool {
        guard !selected.isEmpty else { return true }
        let ids = Set(DeskStore.shared.marks(of: key).map(\.id))
        return ids.isEmpty ? selected.contains(none) : !ids.isDisjoint(with: selected)
    }

    var body: some View {
        let known = Set(desk.markDefs.map(\.id))
        let selected = Self.decode(stored).filter { $0 == Self.none || known.contains($0) }
        Menu {
            ForEach(desk.markDefs) { def in toggle(def.id, def.name, selected) }
            if !desk.markDefs.isEmpty { Divider() }
            toggle(Self.none, "No mark", selected)
            if !selected.isEmpty {
                Divider()
                Button("Show all") { stored = "" }
            }
        } label: {
            Text(selected.isEmpty ? "Marks" : "Marks · \(selected.count)").font(.dsSmall)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Show only tickets with any of the ticked marks")
    }

    private func toggle(_ id: String, _ title: String, _ selected: Set<String>) -> some View {
        Button {
            var s = selected
            if s.contains(id) { s.remove(id) } else { s.insert(id) }
            stored = s.sorted().joined(separator: ",")
        } label: {
            if selected.contains(id) { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }
}
