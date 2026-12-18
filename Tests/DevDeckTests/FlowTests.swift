import Foundation
import Testing
@testable import DevDeck

@Suite struct FlowTests {
    @Test func phases() {
        #expect(FlowPhase.from(jiraStatus: "Waiting for Review") == .review)
        #expect(FlowPhase.from(jiraStatus: "Ready for Integration testing") == .testing)
        #expect(FlowPhase.from(jiraStatus: "Under UAT") == .testing)
        #expect(FlowPhase.from(jiraStatus: "Pre-Prod Ready") == .preprod)
        #expect(FlowPhase.from(jiraStatus: "Awaiting Prod Sanity") == .regression)
        #expect(FlowPhase.from(jiraStatus: "Ready for Release") == .regression)
        #expect(FlowPhase.from(jiraStatus: "In Progress") == .open)
        #expect(FlowPhase.from(jiraStatus: "Done") == nil)
    }

    private func snap(_ json: String) throws -> DeskSnapshot { try JSONDecoder().decode(DeskSnapshot.self, from: Data(json.utf8)) }

    @Test func boardKeepsTicketsWithPRsOrPastOpen() throws {
        let s = try snap(#"""
        {"backlog":[{"key":"A-1","jiraStatus":"To-Do"},{"key":"A-2","jiraStatus":"In Progress","prs":[{"repo":"ss-eui-frontend","num":"5"}]},
                    {"key":"A-3","jiraStatus":"Waiting for Review"},{"key":"A-4","jiraStatus":"Done"}],
         "releases":[{"id":"r-x","tickets":[{"key":"A-5","jiraStatus":"Pre-Prod Ready"}]}]}
        """#)
        let items = FlowBoard.items(s)
        #expect(Set(items.map(\.key)) == ["A-2", "A-3", "A-5"])
        let c = FlowBoard.counts(items)
        #expect(c[.open] == 1 && c[.review] == 1 && c[.preprod] == 1)
    }

    @Test func moveHoldsUntilJiraChangesPhase() throws {
        let held = try snap(#"{"backlog":[{"key":"A-1","jiraStatus":"Waiting for Review"}],"flow":{"A-1":{"lane":"ready","jira":"review"}}}"#)
        let i = try #require(FlowBoard.items(held).first)
        #expect(i.phase == .ready && !i.staleMove)
        let moved = try snap(#"{"backlog":[{"key":"A-1","jiraStatus":"Ready to Test"}],"flow":{"A-1":{"lane":"ready","jira":"review"}}}"#)
        let j = try #require(FlowBoard.items(moved).first)
        #expect(j.phase == .testing && j.staleMove)
    }

    @Test func setAndPruneMoves() throws {
        let data = Data(#"{"backlog":[]}"#.utf8)
        let a = try DeskEdit.setFlowMove(data, key: "A-1", lane: .ready, jira: .review)
        #expect(try DeskJSON.parse(a)["flow"]?["A-1"]?["lane"]?.stringValue == "ready")
        let b = try DeskEdit.setFlowMove(a, key: "A-1", lane: nil, jira: .review)
        #expect(try DeskJSON.parse(b)["flow"]?["A-1"] == nil)
        let c = try DeskEdit.pruneFlowMoves(a, stale: ["A-1"])
        #expect(try DeskJSON.parse(c)["flow"]?["A-1"] == nil)
    }

    @Test func prsGroupedByRepo() {
        let prs = [DeskPR(repo: "ss-eui-frontend", num: "321"), DeskPR(repo: "ss-eui-frontend", num: "322"), DeskPR(repo: "surveysparrow", num: "3098")]
        let g = RepoShort.grouped(prs)
        #expect(g.map(\.0) == ["eui-fe", "AppV1"] && g[0].1.count == 2)
    }

    @Test func kinds() {
        #expect(FlowKind.of(type: "Bug") == .bugs && FlowKind.of(type: "Defect") == .bugs)
        #expect(FlowKind.of(type: "Frontend Development") == .dev && FlowKind.of(type: "Task") == .dev)
        #expect(FlowKind.of(type: "QA Execution") == .other && FlowKind.of(type: nil) == .other)
        #expect(FlowKind.all.includes("Merge Conflict") && !FlowKind.bugs.includes("Task"))
    }
}
