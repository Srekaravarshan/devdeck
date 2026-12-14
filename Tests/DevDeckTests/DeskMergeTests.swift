import Foundation
import Testing
@testable import DevDeck

/// Desk sync: squad line → release PRs go into `releasePrs` and leave the ticket's `prs`.
@Suite struct ReleasePRSyncTests {
    private func pr(_ repo: String, _ n: Int, title: String = "", state: String = "merged",
                    head: String, base: String) -> GitHubPR {
        GitHubPR(ownerRepo: "acme/\(repo)", number: n, title: title, url: "https://github.com/acme/\(repo)/pull/\(n)",
                 state: state, review: nil, head: head, base: base)
    }

    private func desk(ticket: String) -> Data {
        Data("""
        {"releases":[{"id":"r-03dec2026","name":"release/03dec2026","tickets":[\(ticket)]}]}
        """.utf8)
    }

    private func ticket(_ out: Data) throws -> [String: Any] {
        let root = try #require(try JSONSerialization.jsonObject(with: out) as? [String: Any])
        let rel = try #require((root["releases"] as? [[String: Any]])?.first)
        return try #require((rel["tickets"] as? [[String: Any]])?.first)
    }

    private func nums(_ list: Any?) -> [String] { ((list as? [[String: Any]]) ?? []).compactMap { $0["num"] as? String } }

    @Test func promotionListedOnTicketMovesToReleasePRs() throws {
        let data = desk(ticket: """
        {"key":"SSE-1","branch":"sse-squad-core/fix-a","prs":[
          {"repo":"app","num":"10","state":"merged","url":"https://github.com/acme/app/pull/10"},
          {"repo":"app","num":"11","state":"open","url":"https://github.com/acme/app/pull/11"}]}
        """)
        let out = try DeskMerge.sync(data, jira: nil, github: [
            pr("app", 10, head: "sse-squad-core/fix-a", base: "release/03dec2026"),
        ])
        let t = try ticket(out)
        #expect(nums(t["releasePrs"]) == ["10"])
        #expect(nums(t["prs"]) == ["11"])
        #expect(((t["releasePrs"] as? [[String: Any]])?.first?["state"] as? String) == "merged")
    }

    @Test func promotionMatchedBySquadLineEvenWhenNotListed() throws {
        let data = desk(ticket: #"{"key":"SSE-2","squadLine":"sse-squad-core/line","prs":[]}"#)
        let out = try DeskMerge.sync(data, jira: nil, github: [
            pr("app", 20, state: "open", head: "sse-squad-core/line", base: "release/03dec2026"),
        ])
        #expect(nums(try ticket(out)["releasePrs"]) == ["20"])
    }

    @Test func promotionIntoAnotherReleaseIsIgnored() throws {
        let data = desk(ticket: #"{"key":"SSE-3","squadLine":"sse-squad-core/line","prs":[]}"#)
        let out = try DeskMerge.sync(data, jira: nil, github: [
            pr("app", 30, head: "sse-squad-core/line", base: "release/07dec2026"),
        ])
        #expect(nums(try ticket(out)["releasePrs"]).isEmpty)
    }

    @Test func declinedPromotionIsNotAdded() throws {
        let data = desk(ticket: #"{"key":"SSE-4","squadLine":"sse-squad-core/line","prs":[]}"#)
        let out = try DeskMerge.sync(data, jira: nil, github: [
            pr("app", 40, state: "declined", head: "sse-squad-core/line", base: "release/03dec2026"),
        ])
        #expect(nums(try ticket(out)["releasePrs"]).isEmpty)
    }
}

@Suite struct ReleaseWindowTests {
    @Test func onlyReleasesWithin45DaysAreFetched() throws {
        let data = Data("""
        {"releases":[
          {"name":"release/03dec2026","release":"2026-12-14"},
          {"name":"release/01jan2026","release":"2026-01-01"},
          {"name":"release/nodate"},
          {"name":"hotfix/x","release":"2026-12-14"}]}
        """.utf8)
        let f = ISO8601DateFormatter()
        let now = try #require(f.date(from: "2026-12-14T10:00:00Z"))
        #expect(DeskMerge.currentReleaseNames(data, now: now) == ["release/03dec2026", "release/nodate"])
    }
}

@Suite struct GitHubPRTests {
    @Test func promotionAndKeys() {
        let p = GitHubPR(ownerRepo: "acme/app", number: 1, title: "SSE-12 fix", url: "u", state: "open",
                         review: nil, head: "SSE-34-branch", base: "release/03dec2026")
        #expect(p.isPromotion)
        #expect(p.keys == ["SSE-12", "SSE-34"])
        #expect(p.repo == "app")
    }
}

/// Flock column: the worst PR wins, but a PR Flock never reviewed doesn't hide a real verdict.
@Suite struct FlockVerdictTests {
    @Test func notReviewedRanksBelowClean() {
        let w = FlockVerdict.worst([.init(state: .notReviewed), .init(state: .clean)])
        #expect(w?.state == .clean)
    }

    @Test func openFindingsAreSummedAcrossPRs() {
        let w = FlockVerdict.worst([.init(state: .open, high: 1, medium: 2), .init(state: .open, medium: 1, low: 3), .init(state: .clean)])
        #expect(w?.state == .open)
        #expect(w?.high == 1 && w?.medium == 3 && w?.low == 3)
        #expect(w?.text == "7 open")
    }

    @Test func failedBeatsEverything() {
        #expect(FlockVerdict.worst([.init(state: .open, high: 5), .init(state: .failed)])?.state == .failed)
    }

    @Test func emptyHasNoVerdict() { #expect(FlockVerdict.worst([]) == nil) }
}
