import Foundation
import SwiftUI

// One answer to "what is this ticket called?", used by every page so a ticket reads the same
// everywhere: its title first, the key as small muted text. The desk file (backlog and release
// tickets) is the source; Jira summaries Hatch has fetched fill in tickets the desk doesn't list,
// and are cached on disk so they're there at the next launch before Hatch answers.

@MainActor
final class TicketTitles: ObservableObject {
    static let shared = TicketTitles()

    /// Summaries learnt from `hatch status`. A cache, never a source: the desk's title wins.
    @Published private(set) var learnt: [String: String] = [:]

    private static let cacheURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("DevDeck/ticket-titles.json")

    private init() {
        if let d = try? Data(contentsOf: Self.cacheURL), let m = try? JSONDecoder().decode([String: String].self, from: d) { learnt = m }
    }

    /// The title if one is known anywhere, else nil.
    func known(_ key: String) -> String? {
        let desk = DeskStore.shared.info(key).title
        if let desk, !desk.isEmpty { return desk }
        return learnt[key]
    }

    /// What to show as a ticket's name: its title, or the key when no title exists anywhere.
    func display(_ key: String) -> String { known(key) ?? key }

    /// Records Jira summaries from Hatch. Writes the cache only when something new arrives.
    func learn(_ tickets: [HatchStore.TicketEntry]) {
        var m = learnt
        for t in tickets { if let s = t.status?.ticket?.summary, !s.isEmpty, m[t.key] != s { m[t.key] = s } }
        guard m != learnt else { return }
        learnt = m
        guard ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT"] == nil else { return }
        try? FileManager.default.createDirectory(at: Self.cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(m).write(to: Self.cacheURL, options: .atomic)
    }
}

/// Shorthand for `TicketTitles.shared.display(key)`.
@MainActor func ticketTitle(_ key: String) -> String { TicketTitles.shared.display(key) }

/// A ticket as a label: title on top, key below in small muted mono. With no known title the key
/// stands alone as the main text.
struct TicketLabel: View {
    let key: String
    var title: String? = nil          // nil: resolve with `ticketTitle`
    var font: Font = .dsBody
    var lines = 1
    @ObservedObject private var titles = TicketTitles.shared

    var body: some View {
        let t = title ?? titles.display(key)
        VStack(alignment: .leading, spacing: 1) {
            Text(t).font(font).foregroundStyle(Theme.ink).lineLimit(lines)
            if t != key { Text(verbatim: key).font(.dsCaption.monospaced()).foregroundStyle(Theme.ink3).lineLimit(1) }
        }
        .help(t == key ? key : "\(t)\n\(key)")
    }
}

/// A ticket as a compact chip (todo rows, lists of keys): title, then the key muted.
struct TicketChip: View {
    let key: String
    @ObservedObject private var titles = TicketTitles.shared

    var body: some View {
        let t = titles.display(key)
        HStack(spacing: 4) {
            if t != key { Text(t).lineLimit(1).truncationMode(.tail).foregroundStyle(Tag.blue.ink) }
            Text(verbatim: key).font(.dsCaption.monospaced()).foregroundStyle(t == key ? Tag.blue.ink : Theme.ink3)
        }
        .font(.dsSmall)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(Tag.blue.fill, in: .rect(cornerRadius: Radius.tag))
        .frame(maxWidth: 260, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .help(t == key ? key : "\(t)\n\(key)")
    }
}
