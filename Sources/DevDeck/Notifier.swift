import AppKit
import SwiftUI
import UserNotifications

/// System notifications plus the in-app list on Home › Notifications.
/// Jobs: finished / failed. Releases: a warning 3 h before a cutoff while plate items aimed at it
/// aren't tracked in it yet (scheduled ahead, re-planned whenever the plate or the desk changes).
@MainActor
final class Notifier: ObservableObject {
    static let shared = Notifier()

    struct Item: Identifiable {
        let id = UUID()
        let date: Date
        let title: String
        let body: String
        let kind: ProbeResult.Kind
        var page: String?
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var scheduled: [(release: String, at: Date, count: Int)] = []
    @Published var unread = 0
    @AppStorage("notify.jobs") var jobs = true
    @AppStorage("notify.cutoff") var cutoff = true

    /// UNUserNotificationCenter needs a bundle; `swift run` falls back to osascript.
    private var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current() }
    private var asked = false
    private var planned: [String] = []

    /// nil until the system answers; false (denied or failed) means osascript, like before.
    private var authorized: Bool?

    private func authorize() {
        guard !asked, let center else { return }
        asked = true
        center.requestAuthorization(options: [.alert, .sound]) { ok, _ in
            Task { @MainActor in Notifier.shared.authorized = ok }
        }
    }

    func post(_ title: String, _ body: String, kind: ProbeResult.Kind, page: String? = nil) {
        items.insert(Item(date: Date(), title: title, body: body, kind: kind, page: page), at: 0)
        if items.count > 100 { items.removeLast() }
        unread += 1
        guard jobs, ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT"] == nil else { return }
        authorize()
        if let center, authorized == true {
            let c = UNMutableNotificationContent(); c.title = title; c.body = body
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
        } else {
            let script = "display notification \"\(body.replacingOccurrences(of: "\"", with: "'"))\" with title \"DevDeck\" subtitle \"\(title.replacingOccurrences(of: "\"", with: "'"))\""
            DispatchQueue.global().async {
                let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); p.arguments = ["-e", script]; try? p.run()
            }
        }
    }

    /// Re-plans the "cutoff in 3 h" warnings from the current plate and desk.
    func planCutoffWarnings(desk: DeskStore, plate: PlateStore) {
        var plan: [(String, Date, Int)] = []
        for r in desk.upcomingReleases {
            guard let c = r.cutoffDate else { continue }
            let at = c.addingTimeInterval(-3 * 3600)
            let tracked = Set((r.tickets ?? []).map(\.key))
            let missing = plate.open.filter { $0.release == r.id && !tracked.contains($0.key) }.count
            if missing > 0, at > Date() { plan.append((r.name ?? r.id, at, missing)) }
        }
        scheduled = plan.map { (release: $0.0, at: $0.1, count: $0.2) }
        guard let center, ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT"] == nil else { return }
        center.removePendingNotificationRequests(withIdentifiers: planned)
        planned = []
        authorize()
        guard cutoff, !plan.isEmpty, authorized != false else { return }
        for (name, at, n) in plan {
            let c = UNMutableNotificationContent()
            c.title = "\(name) cutoff in 3 h"
            c.body = "\(n) plate item\(n == 1 ? " isn't" : "s aren't") in the release yet."
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(at.timeIntervalSinceNow, 1), repeats: false)
            center.add(UNNotificationRequest(identifier: "cutoff-\(name)", content: c, trigger: trigger))
            planned.append("cutoff-\(name)")
        }
    }
}

/// Home › Notifications.
struct NotificationsView: View {
    @ObservedObject private var n = Notifier.shared
    @EnvironmentObject private var store: ActionStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack(spacing: Space.l) {
                    Toggle("Job notifications", isOn: n.$jobs).toggleStyle(.checkbox)
                    Toggle("Cutoff warnings", isOn: n.$cutoff).toggleStyle(.checkbox)
                    Spacer()
                }
                .font(.dsSmall)
                if !n.scheduled.isEmpty {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text("Coming up").font(.dsSection).foregroundStyle(Theme.ink)
                        ForEach(n.scheduled, id: \.release) { s in
                            HStack(spacing: 8) {
                                Image(systemName: "alarm").foregroundStyle(Tag.orange.ink)
                                Text("\(s.release) cutoff warning").font(.dsBody)
                                Text("\(s.count) plate item\(s.count == 1 ? "" : "s") not in it").font(.dsSmall).foregroundStyle(Theme.ink2)
                                Spacer()
                                Text(s.at.formatted(.dateTime.weekday().hour().minute())).font(.dsSmall).foregroundStyle(Theme.ink2)
                            }
                        }
                    }
                }
                if n.items.isEmpty {
                    EmptyStateView(systemImage: "bell", title: "No notifications",
                                   message: "Finished and failed jobs, Flock results and cutoff warnings collect here.")
                        .frame(maxWidth: .infinity).padding(.top, 60)
                } else {
                    VStack(spacing: 0) {
                        ForEach(n.items) { i in
                            HStack(alignment: .top, spacing: 10) {
                                StatusGlyph(kind: i.kind, size: 9).padding(.top, 4)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(i.title).font(.dsBody).foregroundStyle(Theme.ink)
                                    if !i.body.isEmpty { Text(i.body).font(.dsSmall).foregroundStyle(Theme.ink2) }
                                }
                                Spacer()
                                Text(i.date.clock).font(.dsSmall).foregroundStyle(Theme.ink3)
                            }
                            .padding(.horizontal, Space.m).padding(.vertical, 8)
                            .contentShape(Rectangle())
                            .textSelection(.disabled)   // selectable text would swallow the row's click
                            .onTapGesture { if let p = i.page { store.selectedActionID = p } }
                            Rectangle().fill(Theme.sep).frame(height: 1)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: Radius.card).stroke(Theme.sep))
                }
            }
            .padding(Space.xl).frame(maxWidth: 900, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.page)
        .onAppear { n.unread = 0 }
    }
}
