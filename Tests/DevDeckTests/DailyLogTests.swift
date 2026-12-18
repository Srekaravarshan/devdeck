import Foundation
import Testing
@testable import DevDeck

struct DailyLogTests {
    private let base = Data("""
    {
     "version": 2,
     "todos": [
      {
       "id": "t-1",
       "text": "Fix the scale",
       "owner": "me",
       "status": "open",
       "tickets": [
        "SSE-1"
       ],
       "extra": "kept"
      }
     ]
    }
    """.utf8)
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func decode(_ d: Data) throws -> DeskSnapshot { try JSONDecoder().decode(DeskSnapshot.self, from: d) }

    @Test func stateChangesRecordFromAndTo() throws {
        var d = try DeskEdit.logUpdate(base, LogInput(task: "t-1", kind: .started, text: "picked up"), now: now, id: "l-1")
        d = try DeskEdit.logUpdate(d, LogInput(task: "t-1", kind: .waiting, who: "QA build"), now: now, id: "l-2")
        let s = try decode(d)
        let t = try #require(s.todos?.first)
        #expect(t.status == "waiting" && t.waitingOn == "QA build")
        #expect(s.log?.map(\.kind) == ["started", "waiting"])
        #expect(s.log?.first?.from == "open" && s.log?.first?.to == "doing")
        #expect(s.log?.first?.tickets == ["SSE-1"] && s.log?.first?.text == "picked up")
        #expect(String(data: d, encoding: .utf8)!.contains("\"extra\": \"kept\""))
    }

    @Test func commitmentAndDeferAndDone() throws {
        var d = try DeskEdit.logUpdate(base, LogInput(task: "t-1", kind: .due, day: "2026-12-20"), now: now, id: "l-1")
        d = try DeskEdit.logUpdate(d, LogInput(task: "t-1", kind: .due, text: "QA slipped", day: "2026-12-22"), now: now, id: "l-2")
        d = try DeskEdit.logUpdate(d, LogInput(task: "t-1", kind: .deferred, day: "2026-12-21"), now: now, id: "l-3")
        var s = try decode(d)
        #expect(s.todos?.first?.due == "2026-12-22" && s.todos?.first?.deferredTo == "2026-12-21")
        #expect(s.log?[1].from == "2026-12-20" && s.log?[1].to == "2026-12-22")
        d = try DeskEdit.logUpdate(d, LogInput(task: "t-1", kind: .done, text: "PR #12"), now: now, id: "l-4")
        s = try decode(d)
        #expect(s.todos?.first?.status == "done" && s.todos?.first?.deferredTo == nil && s.todos?.first?.doneAt != nil)
        #expect(s.log?.count == 4)
    }

    @Test func generalNoteAndAddTask() throws {
        var d = try DeskEdit.logUpdate(base, LogInput(task: nil, kind: .note, text: "Release call moved"), now: now, id: "l-1")
        d = try DeskEdit.addTask(d, text: "Write tests", tickets: ["SSE-2"], workId: nil, due: "2026-12-19", now: now, id: "t-2", logID: "l-2")
        let s = try decode(d)
        #expect(s.todos?.count == 2 && s.todos?.last?.due == "2026-12-19" && s.todos?.last?.status == "open")
        #expect(s.log?.map(\.kind) == ["note", "added"] && s.log?.first?.task == nil)
        #expect(throws: DeskEdit.MissingTask.self) { try DeskEdit.logUpdate(d, LogInput(task: "t-9", kind: .done), now: now) }
    }

    @Test func archiveHidesAndLogs() throws {
        var d = try DeskEdit.setArchived(base, task: "t-1", true, now: now, id: "l-1")
        var s = try decode(d)
        #expect(s.todos?.first?.archived == true && s.log?.last?.kind == "archived" && s.log?.last?.tickets == ["SSE-1"])
        d = try DeskEdit.setArchived(d, task: "t-1", false, now: now, id: "l-2")
        s = try decode(d)
        #expect(s.todos?.first?.archived == nil && s.log?.map(\.kind) == ["archived", "unarchived"])
        #expect(!String(data: d, encoding: .utf8)!.contains("\"archived\": true"))
    }

    @Test func sourceLabels() {
        #expect(LogSource(raw: "https://acme.slack.com/archives/C1/p123", who: nil, kind: "due").label == "Slack")
        #expect(LogSource(raw: "https://x.atlassian.net/browse/SSE-1", who: nil, kind: "note").label == "Jira SSE-1")
        #expect(LogSource(raw: "https://github.com/o/repo/pull/12", who: nil, kind: "note").label == "repo #12")
        let p = LogSource(raw: "in person", who: "Amal", kind: "due")
        #expect(p.label == "In person · Amal" && p.url == nil)
    }

    @Test func sourceIsLogged() throws {
        let data = Data(#"{"todos":[{"id":"t-1","owner":"me","status":"doing"}]}"#.utf8)
        var input = LogInput(task: "t-1", kind: .note, text: "design changed")
        input.source = " https://acme.slack.com/archives/C1/p1 "
        let out = try DeskEdit.logUpdate(data, input)
        let root = try DeskJSON.parse(out)
        #expect(root["log"]?.arrayValue?.last?["source"]?.stringValue == "https://acme.slack.com/archives/C1/p1")
    }

    @Test func decisionKinds() throws {
        #expect(LogKind.decision.group == .changes && LogKind.due.group == .commitments && LogKind.blocked.group == .status)
        #expect(LogKind.design.needsText && !LogKind.done.needsText && LogKind.decision.state == nil)
        let data = Data(#"{"todos":[{"id":"t-1","owner":"me","status":"doing"}]}"#.utf8)
        let out = try DeskEdit.logUpdate(data, LogInput(task: "t-1", kind: .decision, text: "Amal: keep 5-point only"))
        let root = try DeskJSON.parse(out)
        #expect(root["todos"]?.arrayValue?.first?["status"]?.stringValue == "doing")
        #expect(root["log"]?.arrayValue?.last?["kind"]?.stringValue == "decision")
    }
}
