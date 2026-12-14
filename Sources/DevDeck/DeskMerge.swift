import Foundation

// DevDeck's own desk sync (DeskSync.swift) merges Jira and GitHub data into the desk file here.
// Claude sessions write the same file, so each sync only touches the fields the app owns and leaves
// everything else as it is (README › Desk sync › Who owns what):
//
//   app (Jira)   backlog membership (the user's open assigned issues that aren't in a release) and, per
//                ticket in the backlog or a release: title (Jira's summary wins), jiraStatus, type,
//                priority, labels, fixVersions, updated, url; plus backlogAt
//   app (GitHub) per PR it finds: state, review, url (an open or merged one is added to `prs` when missing); a release ticket's
//                `branch` when it has none; and a release ticket's squad line → release PRs into `releasePrs` (moved out
//                of `prs` when they were listed there)
//   app (manual) releases with "source": "manual" (added in the app)
//   Claude       everything else: releases from the calendar, membership, status, notes, squadLine,
//                releasePrs, checks, work, collections, todos, testing
//
// Foundation only, like DeskWriter, so it can be tested on its own.

struct JiraIssue: Equatable {
    var key: String
    var title: String?
    var status: String?
    /// Jira's status category key: new / indeterminate / done.
    var category: String?
    var type: String?
    var priority: String?
    var labels: [String] = []
    var fixVersions: [String] = []
    /// yyyy-MM-dd
    var updated: String?
    var url: String?

    var isDone: Bool { category == "done" }
}

struct GitHubPR: Equatable {
    /// owner/name
    var ownerRepo: String
    var number: Int
    var title: String
    var url: String
    /// open / merged / declined (the desk's words)
    var state: String
    /// approved / changes_requested / review_required, when GitHub has a decision
    var review: String?
    var head: String
    var base: String

    var repo: String { String(ownerRepo.split(separator: "/").last ?? Substring(ownerRepo)) }

    /// Ticket keys named in the title or the head branch.
    var keys: Set<String> { Set(DeskMerge.ticketKeys(in: title) + DeskMerge.ticketKeys(in: head)) }

    /// A squad line → release branch promotion. Those are Claude-tracked `releasePrs`, never ticket `prs`.
    var isPromotion: Bool { base.hasPrefix("release/") }
}

enum DeskMerge {
    /// A file to start from when there is none yet.
    static let emptyDesk = Data("{\n \"version\": 2,\n \"title\": \"Desk\"\n}".utf8)

    static func ticketKeys(in text: String) -> [String] {
        let re = try! NSRegularExpression(pattern: "(?<![A-Za-z0-9])[A-Z][A-Z0-9]+-[0-9]+")
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    /// Keys of every ticket in a release (to fetch Jira data for the ones the user isn't assigned).
    static func releaseKeys(_ data: Data) -> [String] {
        guard let root = try? DeskJSON.parse(data) else { return [] }
        return (root["releases"]?.arrayValue ?? []).flatMap { ($0["tickets"]?.arrayValue ?? []).compactMap { $0["key"]?.stringValue } }
    }

    /// Applies a complete Jira fetch. `assigned` is the user's JQL result (every page); `others` is extra
    /// data for release tickets outside it. Release tickets get their Jira fields in place; the backlog becomes
    /// the assigned issues that aren't done and aren't in a release, each keeping fields the app doesn't own.
    static func applyJira(_ root: inout DeskJSON, assigned: [JiraIssue], others: [JiraIssue], now: Date) {
        var byKey: [String: JiraIssue] = [:]
        for i in others + assigned { byKey[i.key] = i }

        var releases = root["releases"]?.arrayValue ?? []
        var inRelease = Set<String>()
        for r in releases.indices {
            guard var tickets = releases[r]["tickets"]?.arrayValue else { continue }
            for t in tickets.indices {
                guard let key = tickets[t]["key"]?.stringValue else { continue }
                inRelease.insert(key)
                if let issue = byKey[key] { setJira(&tickets[t], issue) }
            }
            releases[r]["tickets"] = .array(tickets)
        }
        if root["releases"] != nil { root["releases"] = .array(releases) }

        let wanted = assigned.filter { !$0.isDone && !inRelease.contains($0.key) }
        let wantedKeys = Set(wanted.map(\.key))
        let old = root["backlog"]?.arrayValue ?? []
        var backlog: [DeskJSON] = []
        var seen = Set<String>()
        for item in old {   // existing items keep their place
            guard let key = item["key"]?.stringValue, wantedKeys.contains(key), !seen.contains(key), let issue = byKey[key] else { continue }
            var item = item
            setJira(&item, issue)
            backlog.append(item)
            seen.insert(key)
        }
        for issue in wanted where !seen.contains(issue.key) {   // new ones in Jira's order
            var item = DeskJSON.object([("key", .string(issue.key))])
            setJira(&item, issue)
            item["prs"] = .array([])
            backlog.append(item)
            seen.insert(issue.key)
        }
        if backlog != old || root["backlog"] == nil { root["backlog"] = .array(backlog) }
    }

    private static func setJira(_ t: inout DeskJSON, _ i: JiraIssue) {
        set(&t, "title", i.title)
        set(&t, "jiraStatus", i.status)
        set(&t, "type", i.type)
        set(&t, "priority", i.priority)
        t["labels"] = .array(i.labels.map(DeskJSON.string))
        t["fixVersions"] = .array(i.fixVersions.map(DeskJSON.string))
        set(&t, "updated", i.updated)
        set(&t, "url", i.url)
    }

    /// Sets a value when there is one; never clears a field Jira didn't return.
    private static func set(_ t: inout DeskJSON, _ field: String, _ v: String?) {
        if let v, !v.isEmpty { t[field] = .string(v) }
    }

    /// Attaches the user's PRs to the desk tickets they name (backlog items and release tickets). A PR already
    /// listed (same URL, or same repo and number) gets its state, review and URL updated; a new one is added.
    /// PRs the fetch didn't return are left alone: Claude may track teammates' PRs there.
    static func applyGitHub(_ root: inout DeskJSON, prs: [GitHubPR]) {
        let ticketPRs = prs.filter { !$0.isPromotion }
        let promotions = prs.filter(\.isPromotion)
        guard !prs.isEmpty else { return }
        func merge(_ t: inout DeskJSON, isRelease: Bool, release: String? = nil) {
            guard let key = t["key"]?.stringValue else { return }
            if let release { mergePromotions(&t, key: key, release: release, promotions: promotions) }
            let mine = ticketPRs.filter { $0.keys.contains(key) }
            guard !mine.isEmpty else { return }
            var list = t["prs"]?.arrayValue ?? []
            for pr in mine {
                let num = String(pr.number)
                let i = list.firstIndex { e in
                    e["url"]?.stringValue == pr.url
                        || (e["num"]?.stringValue == num && [pr.repo, pr.ownerRepo].contains(e["repo"]?.stringValue ?? ""))
                }
                // A closed-unmerged PR is only worth updating, not adding: it would be noise, and a shared PR
                // id joins tickets into one fix group.
                if i == nil, pr.state == "declined" { continue }
                var e = i.map { list[$0] } ?? .object([("repo", .string(pr.repo)), ("num", .string(num))])
                e["state"] = .string(pr.state)
                e["url"] = .string(pr.url)
                e["review"] = pr.review.map(DeskJSON.string)
                if let i { list[i] = e } else { list.append(e) }
            }
            t["prs"] = .array(list)
            if isRelease, (t["branch"]?.stringValue ?? "").isEmpty, let head = mine.first(where: { $0.state != "declined" })?.head {
                t["branch"] = .string(head)
            }
        }
        if var releases = root["releases"]?.arrayValue {
            for r in releases.indices {
                guard var tickets = releases[r]["tickets"]?.arrayValue else { continue }
                let name = releases[r]["name"]?.stringValue
                for t in tickets.indices { merge(&tickets[t], isRelease: true, release: name) }
                releases[r]["tickets"] = .array(tickets)
            }
            root["releases"] = .array(releases)
        }
        if var backlog = root["backlog"]?.arrayValue {
            for b in backlog.indices { merge(&backlog[b], isRelease: false) }
            root["backlog"] = .array(backlog)
        }
    }

    /// A release ticket's promotion PRs (its squad line → this release): the PR's head is the ticket's
    /// squad line (`squadLine`, or a `branch` that is one), its title names the ticket, or the ticket already
    /// lists it among its `prs`. Those go into `releasePrs` with GitHub's state, and leave `prs`.
    private static func mergePromotions(_ t: inout DeskJSON, key: String, release: String, promotions: [GitHubPR]) {
        let lines = [t["squadLine"]?.stringValue, t["branch"]?.stringValue].compactMap { $0 }.filter { $0.hasPrefix("sse-squad-") }
        var ticketList = t["prs"]?.arrayValue ?? []
        let listedURLs = Set(ticketList.compactMap { $0["url"]?.stringValue })
        let mine = promotions.filter { p in
            p.base == release && (lines.contains(p.head) || p.keys.contains(key) || listedURLs.contains(p.url))
        }
        guard !mine.isEmpty else { return }
        var list = t["releasePrs"]?.arrayValue ?? []
        for pr in mine {
            let num = String(pr.number)
            let i = list.firstIndex { e in
                e["url"]?.stringValue == pr.url || (e["num"]?.stringValue == num && [pr.repo, pr.ownerRepo].contains(e["repo"]?.stringValue ?? ""))
            }
            if i == nil, pr.state == "declined" { continue }
            var e = i.map { list[$0] } ?? .object([("repo", .string(pr.repo)), ("num", .string(num))])
            e["state"] = .string(pr.state)
            e["url"] = .string(pr.url)
            e["review"] = pr.review.map(DeskJSON.string)
            if let i { list[i] = e } else { list.append(e) }
            ticketList.removeAll { $0["url"]?.stringValue == pr.url }
        }
        t["releasePrs"] = .array(list)
        t["prs"] = .array(ticketList)
    }

    /// Names of the desk's releases that ship within 45 days either side of `now` (their promotion PRs are worth fetching).
    static func currentReleaseNames(_ data: Data, now: Date = Date()) -> [String] {
        guard let root = try? DeskJSON.parse(data) else { return [] }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = TimeZone(identifier: "UTC")
        return (root["releases"]?.arrayValue ?? []).compactMap { r -> String? in
            guard let name = r["name"]?.stringValue, name.hasPrefix("release/") else { return nil }
            guard let d = (r["release"]?.stringValue).flatMap({ f.date(from: String($0.prefix(10))) }) else { return name }
            return abs(d.timeIntervalSince(now)) <= 45 * 86_400 ? name : nil
        }
    }

    /// One sync: parses the file (or starts an empty desk), applies what was fetched, and returns the new
    /// bytes, or the same bytes when nothing changed (so the file isn't rewritten and `exportedAt` keeps its value).
    static func sync(_ data: Data?, jira: (assigned: [JiraIssue], others: [JiraIssue])?, github: [GitHubPR]?, now: Date = Date()) throws -> Data {
        let original = data ?? emptyDesk
        var root = try DeskJSON.parse(original)
        let before = root
        if let jira { applyJira(&root, assigned: jira.assigned, others: jira.others, now: now) }
        if let github { applyGitHub(&root, prs: github) }
        if jira != nil, root != before || root["backlogAt"] == nil { root["backlogAt"] = .string(DeskEdit.stamp(now)) }
        guard root != before || data == nil else { return original }
        root["exportedAt"] = .string(DeskEdit.stamp(now))
        return root.serialized()
    }

    // MARK: Manual releases

    struct ReleaseError: Error, LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// `release/07dec2026` → `r-07dec2026`, the id Claude's calendar sync uses, so when the calendar later
    /// brings the same release Claude fills in this record instead of adding a second one.
    static func releaseID(forName name: String) -> String {
        let tail = name.hasPrefix("release/") ? String(name.dropFirst("release/".count)) : name
        let slug = tail.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
        return "r-" + slug.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    /// `release/` + the release day as ddmmmyyyy (`release/07dec2026`), the usual branch name.
    static func defaultReleaseName(for day: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "ddMMMyyyy"
        return "release/" + f.string(from: day).lowercased()
    }

    /// Adds a manual release, or (with `editing`) updates the cutoff and release day of one added in the app.
    static func saveRelease(_ data: Data?, name: String, cutoff: Date, releaseDay: String, editing: String? = nil, now: Date = Date()) throws -> Data {
        var root = try DeskJSON.parse(data ?? emptyDesk)
        var releases = root["releases"]?.arrayValue ?? []
        let id = editing ?? releaseID(forName: name)
        guard id.count > 2 else { throw ReleaseError(message: "Give the release a name.") }
        if let editing {
            guard let i = releases.firstIndex(where: { $0["id"]?.stringValue == editing }) else { throw DeskEdit.MissingRelease(id: editing) }
            guard releases[i]["source"]?.stringValue == "manual" else { throw ReleaseError(message: "Only releases added in DevDeck can be edited here.") }
            releases[i]["cutoff"] = .string(DeskEdit.stamp(cutoff))
            releases[i]["release"] = .string(releaseDay)
        } else {
            guard !releases.contains(where: { $0["id"]?.stringValue == id }) else { throw ReleaseError(message: "\(name) is already on the desk.") }
            releases.append(.object([
                ("id", .string(id)), ("name", .string(name)), ("cutoff", .string(DeskEdit.stamp(cutoff))),
                ("release", .string(releaseDay)), ("source", .string("manual")), ("tickets", .array([])),
            ]))
        }
        root["releases"] = .array(releases)
        root["exportedAt"] = .string(DeskEdit.stamp(now))
        return root.serialized()
    }

    /// Removes a release added in the app; only while it has no tickets, so no membership is lost.
    static func deleteRelease(_ data: Data, id: String, now: Date = Date()) throws -> Data {
        var root = try DeskJSON.parse(data)
        var releases = root["releases"]?.arrayValue ?? []
        guard let i = releases.firstIndex(where: { $0["id"]?.stringValue == id }) else { throw DeskEdit.MissingRelease(id: id) }
        guard releases[i]["source"]?.stringValue == "manual" else { throw ReleaseError(message: "Only releases added in DevDeck can be deleted here.") }
        guard (releases[i]["tickets"]?.arrayValue ?? []).isEmpty else { throw ReleaseError(message: "Move its tickets out first.") }
        releases.remove(at: i)
        root["releases"] = .array(releases)
        root["exportedAt"] = .string(DeskEdit.stamp(now))
        return root.serialized()
    }
}
