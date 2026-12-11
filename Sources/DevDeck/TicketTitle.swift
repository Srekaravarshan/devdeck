import AppKit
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
/// stands alone as the main text. The key opens the ticket in Jira (desk link, else Settings' Jira base).
struct TicketLabel: View {
    let key: String
    var title: String? = nil          // nil: resolve with `ticketTitle`
    var font: Font = .dsBody
    var lines = 1
    var linksKey = true
    @ObservedObject private var titles = TicketTitles.shared

    var body: some View {
        let t = title ?? titles.display(key)
        VStack(alignment: .leading, spacing: 1) {
            Text(t).font(font).foregroundStyle(Theme.ink).lineLimit(lines).help(t == key ? key : "\(t)\n\(key)")
            if t != key {
                if linksKey { JiraKeyLink(key: key) }
                else { Text(verbatim: key).font(.dsCaption.monospaced()).foregroundStyle(Theme.ink3).lineLimit(1) }
            }
        }
    }
}

/// The ticket's Jira link: the desk's `url`, else the Settings Jira base + key.
@MainActor
func ticketJiraURL(_ key: String) -> URL? {
    DeskStore.shared.info(key).url.flatMap(URL.init(string:)) ?? jiraURL(key)
}

/// A ticket key that opens the ticket in Jira: muted mono text, pointing hand and accent underline on
/// hover. A button, so a click on it never reaches the row (no select, no double-click open).
struct JiraKeyLink: View {
    let key: String
    var font: Font = .dsCaption.monospaced()
    @State private var hovering = false

    var body: some View {
        let url = ticketJiraURL(key)
        Button { if let url { NSWorkspace.shared.open(url) } } label: {
            Text(verbatim: key).font(font).lineLimit(1)
                .foregroundStyle(hovering && url != nil ? Theme.accentInk : Theme.ink3)
                .underline(hovering && url != nil)
        }
        .buttonStyle(.plain)
        .disabled(url == nil)
        .onHover { inside in
            guard url != nil else { return }
            hovering = inside
            if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
        .help(url == nil ? "\(key) (set the Jira base URL in Settings to open it)" : "Open \(key) in Jira")
        .contextMenu { Button("Copy Key") { copy(key) } }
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
