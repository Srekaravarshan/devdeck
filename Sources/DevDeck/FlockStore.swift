import Foundation
import Security
import SwiftUI

// Flock review state per ticket PR, read from Flock's MCP server (Streamable HTTP, JSON-RPC).
// Read-only: DevDeck only calls `list_reviews` and `get_review_status`; it never submits or rechecks.

/// DevDeck's own Keychain item for the Flock API key (`flk_…`, Flock Settings › API keys).
enum FlockKey {
    private static let service = "local.devdeck.flock-api-key", account = "flock"

    static func read() -> String? {
        if let k = ProcessInfo.processInfo.environment["DEVDECK_FLOCK_KEY"] { return k.isEmpty ? nil : k }
        // Snapshot runs never touch the Keychain (a prompt would block the shot).
        guard ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT"] == nil else { return nil }
        var out: CFTypeRef?
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    @discardableResult
    static func save(_ key: String) -> Bool {
        delete()
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecAttrLabel as String: "DevDeck Flock API key",
                                kSecValueData as String: Data(key.utf8)]
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func delete() {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }
}

/// One PR's latest Flock run, boiled down for a table cell.
struct FlockVerdict: Equatable {
    enum State: Int { case notReviewed, clean, reviewing, reverifying, needsReverify, open, failed }
    var state: State
    var high = 0, medium = 0, low = 0

    var open: Int { high + medium + low }

    var text: String {
        switch state {
        case .notReviewed: "Not reviewed"
        case .clean: "Clean"
        case .reviewing: "Reviewing"
        case .reverifying: "Re-verifying"
        case .needsReverify: "Re-verify"
        case .open: "\(open) open"
        case .failed: "Failed"
        }
    }

    var tag: Tag {
        switch state {
        case .clean: .green
        case .reviewing, .reverifying: .blue
        case .needsReverify: .orange
        case .open: high > 0 ? .red : .orange
        case .failed: .red
        case .notReviewed: .grey
        }
    }

    var detail: String {
        let counts = [high > 0 ? "\(high) high" : nil, medium > 0 ? "\(medium) medium" : nil, low > 0 ? "\(low) low" : nil].compactMap { $0 }
        return counts.isEmpty ? text : text + ": " + counts.joined(separator: " · ")
    }

    /// The worst of several PRs (tickets fixed in more than one repo).
    static func worst(_ vs: [FlockVerdict]) -> FlockVerdict? {
        guard var w = vs.max(by: { rank($0) < rank($1) }) else { return nil }
        if w.state == .open { w.high = vs.map(\.high).reduce(0, +); w.medium = vs.map(\.medium).reduce(0, +); w.low = vs.map(\.low).reduce(0, +) }
        return w
    }

    private static func rank(_ v: FlockVerdict) -> Int {
        [FlockVerdict.State.notReviewed: -1, .clean: 0, .reviewing: 2, .reverifying: 3, .needsReverify: 4, .open: 5, .failed: 6][v.state] ?? 0
    }
}

/// Fetches and caches Flock verdicts by PR (`owner/repo#number`). Cells ask; it fetches in the background.
@MainActor
final class FlockStore: ObservableObject {
    static let shared = FlockStore()
    static let endpoint = URL(string: "https://sparrow-pr-review.sparrowapps.com/mcp")!
    private static let maxAge: TimeInterval = 5 * 60

    @Published private(set) var verdicts: [String: FlockVerdict] = [:]
    @Published private(set) var error: String?
    private var fetchedAt: [String: Date] = [:]
    private var inFlight: Set<String> = []
    private var queue: [String] = []
    private var running = 0
    private var session: String?
    private lazy var key = FlockKey.read()

    var hasKey: Bool { key != nil }

    func keyChanged() {
        key = FlockKey.read(); session = nil; error = nil
        fetchedAt.removeAll()
        verdicts.removeAll()
    }

    /// `owner/repo#n` for a desk PR, or nil when it isn't a GitHub PR.
    static func ref(_ pr: DeskPR) -> String? {
        guard let repo = pr.ownerRepo else { return nil }
        let num = pr.num.flatMap { Int($0.trimmingCharacters(in: CharacterSet(charactersIn: "#"))) }
            ?? pr.url.flatMap(URL.init(string:)).flatMap { u in u.pathComponents.count >= 5 ? Int(u.pathComponents[4]) : nil }
        return num.map { "\(repo)#\($0)" }
    }

    /// The cached verdict; asks for a fetch when it's missing or older than five minutes.
    func verdict(_ ref: String) -> FlockVerdict? {
        if key != nil, !inFlight.contains(ref), (fetchedAt[ref].map { Date().timeIntervalSince($0) > Self.maxAge } ?? true) {
            inFlight.insert(ref)
            queue.append(ref)
            // Defer: this runs during a view update, which mustn't publish changes.
            Task { @MainActor in self.pump() }
        }
        return verdicts[ref]
    }

    private func pump() {
        while running < 4, !queue.isEmpty {
            let ref = queue.removeFirst()
            running += 1
            Task {
                let v = await fetch(ref)
                running -= 1
                inFlight.remove(ref)
                fetchedAt[ref] = Date()
                if let v, verdicts[ref] != v { verdicts[ref] = v }
                pump()
            }
        }
    }

    private func fetch(_ ref: String) async -> FlockVerdict? {
        let parts = ref.split(separator: "#")
        guard parts.count == 2, let n = Int(parts[1]) else { return nil }
        do {
            guard let list = try await tool("list_reviews", ["repo": String(parts[0]), "pull_number": n, "limit": 1]),
                  let run = (list["reviews"] as? [[String: Any]])?.first else { return FlockVerdict(state: .notReviewed) }
            let runID = run["runId"] as? String ?? ""
            let status = run["status"] as? String ?? ""
            var v = FlockVerdict(state: .clean)
            if status == "failed" { v.state = .failed; return v }
            if status != "complete" { v.state = .reviewing; return v }
            let f = (run["summary"] as? [String: Any])?["findings"] as? [String: Any] ?? [:]
            v.high = f["high"] as? Int ?? 0; v.medium = f["medium"] as? Int ?? 0; v.low = f["low"] as? Int ?? 0
            // A re-verify can resolve findings (or raise new ones): when there is one, its counts win.
            if let st = try await tool("get_review_status", ["run_id": runID]), let rc = st["recheck"] as? [String: Any] {
                if (rc["status"] as? String).map({ $0 != "done" && $0 != "failed" }) == true { v.state = .reverifying; return v }
                let still = (rc["stillOpen"] as? Int ?? 0) + (rc["newIssues"] as? Int ?? 0)
                if rc["needsReverify"] as? Bool == true { v.state = .needsReverify }
                if still == 0 { v.high = 0; v.medium = 0; v.low = 0 }
                else if still < v.open { v.high = min(v.high, still); v.medium = min(v.medium, still - v.high); v.low = still - v.high - v.medium }
            }
            if v.state == .clean, v.open > 0 { v.state = .open }
            error = nil
            return v
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    // MARK: MCP over Streamable HTTP

    private func tool(_ name: String, _ args: [String: Any]) async throws -> [String: Any]? {
        if session == nil { try await initialize() }
        let r = try await rpc("tools/call", ["name": name, "arguments": args])
        guard let res = r?["result"] as? [String: Any], res["isError"] as? Bool != true,
              let text = ((res["content"] as? [[String: Any]])?.first)?["text"] as? String else { return nil }
        return try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
    }

    private func initialize() async throws {
        _ = try await rpc("initialize", ["protocolVersion": "2025-03-26", "capabilities": [String: Any](),
                                         "clientInfo": ["name": "DevDeck", "version": "1"]])
        _ = try await rpc("notifications/initialized", nil, notify: true)
    }

    private func rpc(_ method: String, _ params: [String: Any]?, notify: Bool = false) async throws -> [String: Any]? {
        guard let key else { return nil }
        var body: [String: Any] = ["jsonrpc": "2.0", "method": method]
        if let params { body["params"] = params }
        if !notify { body["id"] = Int.random(in: 1...1_000_000) }
        var req = URLRequest(url: Self.endpoint, timeoutInterval: 30)
        req.httpMethod = "POST"
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        req.setValue("curl/8.7.1", forHTTPHeaderField: "User-Agent")   // the endpoint's firewall turns away unknown clients
        if let session { req.setValue(session, forHTTPHeaderField: "Mcp-Session-Id") }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let http = resp as? HTTPURLResponse
        if let s = http?.value(forHTTPHeaderField: "Mcp-Session-Id") { session = s }
        switch http?.statusCode ?? 0 {
        case 200..<300: break
        case 401: throw FlockError("Flock refused the API key (401): check Settings › Flock")
        case 404 where session != nil: session = nil; throw FlockError("Flock session expired; retrying on the next refresh")
        case let c: throw FlockError("Flock returned HTTP \(c)")
        }
        if notify || data.isEmpty { return nil }
        var text = String(decoding: data, as: UTF8.self)
        if !text.hasPrefix("{") {   // event stream: the last data line holds the reply
            text = text.split(separator: "\n").last { $0.hasPrefix("data:") }.map { String($0.dropFirst(5)) } ?? ""
        }
        return try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
    }
}

struct FlockError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

/// Settings › Flock: the API key DevDeck reads Flock reviews with.
struct FlockSettingsSection: View {
    @State private var key = ""
    @State private var note: String?
    @ObservedObject private var flock = FlockStore.shared

    var body: some View {
        Section("Flock") {
            HStack {
                SecureField("API key", text: $key, prompt: Text(flock.hasKey ? "Saved in Keychain" : "flk_…"))
                Button("Save") {
                    note = FlockKey.save(key.trimmingCharacters(in: .whitespacesAndNewlines)) ? "Saved. The Flock column refreshes now." : "Couldn't save to the Keychain."
                    key = ""
                    flock.keyChanged()
                }
                .disabled(!key.hasPrefix("flk_"))
                if flock.hasKey { Button("Remove") { FlockKey.delete(); flock.keyChanged(); note = nil } }
            }
            Text("Read-only: the Flock column looks up each ticket PR's latest review (list_reviews, get_review_status). Key from Flock Settings › API keys.")
                .font(.caption).foregroundStyle(.secondary)
            if let e = flock.error { Text(e).font(.caption).foregroundStyle(Theme.red) }
            if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
        }
    }
}
