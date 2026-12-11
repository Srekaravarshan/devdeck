import Foundation

// Edits ~/.config/devdeck/cutoff-desk.json in place. Claude sessions write the same file (Python
// `json.dump(indent=1, ensure_ascii=False)`), so this keeps their format: key order, raw number text,
// 1-space indent, unescaped non-ASCII and slashes. A change then shows up as a small diff, and fields
// DevDeck's models don't know about survive. Foundation only, so it can be tested on its own.

indirect enum DeskJSON: Equatable {
    case object([(String, DeskJSON)])
    case array([DeskJSON])
    case string(String)
    case number(String)      // raw text, never reformatted
    case bool(Bool)
    case null

    static func == (a: DeskJSON, b: DeskJSON) -> Bool {
        switch (a, b) {
        case let (.object(x), .object(y)): return x.count == y.count && zip(x, y).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
        case let (.array(x), .array(y)): return x == y
        case let (.string(x), .string(y)): return x == y
        case let (.number(x), .number(y)): return x == y
        case let (.bool(x), .bool(y)): return x == y
        case (.null, .null): return true
        default: return false
        }
    }

    subscript(key: String) -> DeskJSON? {
        get { if case .object(let kv) = self { return kv.first { $0.0 == key }?.1 }; return nil }
        set {
            guard case .object(var kv) = self else { return }
            if let i = kv.firstIndex(where: { $0.0 == key }) {
                if let v = newValue { kv[i].1 = v } else { kv.remove(at: i) }
            } else if let v = newValue {
                kv.append((key, v))
            }
            self = .object(kv)
        }
    }

    var stringValue: String? { if case .string(let s) = self { return s }; return nil }
    var arrayValue: [DeskJSON]? { if case .array(let a) = self { return a }; return nil }

    // MARK: Parse

    struct ParseError: Error, LocalizedError {
        let offset: Int
        var errorDescription: String? { "Invalid JSON at byte \(offset)" }
    }

    static func parse(_ data: Data) throws -> DeskJSON {
        var p = Parser(bytes: [UInt8](data))
        p.skipSpace()
        let v = try p.value()
        p.skipSpace()
        guard p.i == p.bytes.count else { throw ParseError(offset: p.i) }
        return v
    }

    private struct Parser {
        let bytes: [UInt8]
        var i = 0

        mutating func skipSpace() { while i < bytes.count, [0x20, 0x0A, 0x0D, 0x09].contains(bytes[i]) { i += 1 } }

        mutating func expect(_ b: UInt8) throws {
            guard i < bytes.count, bytes[i] == b else { throw ParseError(offset: i) }
            i += 1
        }

        mutating func literal(_ s: String) throws {
            for b in s.utf8 { try expect(b) }
        }

        mutating func value() throws -> DeskJSON {
            guard i < bytes.count else { throw ParseError(offset: i) }
            switch bytes[i] {
            case UInt8(ascii: "{"):
                i += 1; skipSpace()
                var kv: [(String, DeskJSON)] = []
                if i < bytes.count, bytes[i] == UInt8(ascii: "}") { i += 1; return .object(kv) }
                while true {
                    skipSpace()
                    let k = try string()
                    skipSpace(); try expect(UInt8(ascii: ":")); skipSpace()
                    kv.append((k, try value()))
                    skipSpace()
                    if i < bytes.count, bytes[i] == UInt8(ascii: ",") { i += 1; continue }
                    try expect(UInt8(ascii: "}"))
                    return .object(kv)
                }
            case UInt8(ascii: "["):
                i += 1; skipSpace()
                var a: [DeskJSON] = []
                if i < bytes.count, bytes[i] == UInt8(ascii: "]") { i += 1; return .array(a) }
                while true {
                    skipSpace()
                    a.append(try value())
                    skipSpace()
                    if i < bytes.count, bytes[i] == UInt8(ascii: ",") { i += 1; continue }
                    try expect(UInt8(ascii: "]"))
                    return .array(a)
                }
            case UInt8(ascii: "\""): return .string(try string())
            case UInt8(ascii: "t"): try literal("true"); return .bool(true)
            case UInt8(ascii: "f"): try literal("false"); return .bool(false)
            case UInt8(ascii: "n"): try literal("null"); return .null
            default:
                let start = i
                while i < bytes.count, "+-0123456789.eE".utf8.contains(bytes[i]) { i += 1 }
                guard i > start else { throw ParseError(offset: i) }
                return .number(String(decoding: bytes[start..<i], as: UTF8.self))
            }
        }

        mutating func hex4() throws -> UInt32 {
            guard i + 4 <= bytes.count, let v = UInt32(String(decoding: bytes[i..<i + 4], as: UTF8.self), radix: 16) else { throw ParseError(offset: i) }
            i += 4
            return v
        }

        mutating func string() throws -> String {
            try expect(UInt8(ascii: "\""))
            var out = [UInt8]()
            while true {
                guard i < bytes.count else { throw ParseError(offset: i) }
                let b = bytes[i]; i += 1
                if b == UInt8(ascii: "\"") { break }
                guard b == UInt8(ascii: "\\") else { out.append(b); continue }
                guard i < bytes.count else { throw ParseError(offset: i) }
                let e = bytes[i]; i += 1
                switch e {
                case UInt8(ascii: "n"): out.append(0x0A)
                case UInt8(ascii: "t"): out.append(0x09)
                case UInt8(ascii: "r"): out.append(0x0D)
                case UInt8(ascii: "b"): out.append(0x08)
                case UInt8(ascii: "f"): out.append(0x0C)
                case UInt8(ascii: "u"):
                    var u = try hex4()
                    if (0xD800..<0xDC00).contains(u), i + 6 <= bytes.count, bytes[i] == UInt8(ascii: "\\"), bytes[i + 1] == UInt8(ascii: "u") {
                        i += 2
                        let lo = try hex4()
                        u = 0x10000 + ((u - 0xD800) << 10) + (lo - 0xDC00)
                    }
                    out.append(contentsOf: Array(String(Character(Unicode.Scalar(u) ?? "\u{FFFD}")).utf8))
                default: out.append(e)   // \" \\ \/
                }
            }
            return String(decoding: out, as: UTF8.self)
        }
    }

    // MARK: Serialize (Python json.dumps(indent=1, ensure_ascii=False) style)

    func serialized() -> Data {
        var s = ""
        write(into: &s, depth: 0)
        return Data(s.utf8)
    }

    private func write(into s: inout String, depth: Int) {
        let pad = String(repeating: " ", count: depth + 1)
        let close = String(repeating: " ", count: depth)
        switch self {
        case .object(let kv):
            if kv.isEmpty { s += "{}"; return }
            s += "{\n"
            for (n, (k, v)) in kv.enumerated() {
                s += pad; Self.quote(k, into: &s); s += ": "
                v.write(into: &s, depth: depth + 1)
                s += n == kv.count - 1 ? "\n" : ",\n"
            }
            s += close + "}"
        case .array(let a):
            if a.isEmpty { s += "[]"; return }
            s += "[\n"
            for (n, v) in a.enumerated() {
                s += pad
                v.write(into: &s, depth: depth + 1)
                s += n == a.count - 1 ? "\n" : ",\n"
            }
            s += close + "]"
        case .string(let v): Self.quote(v, into: &s)
        case .number(let v): s += v
        case .bool(let v): s += v ? "true" : "false"
        case .null: s += "null"
        }
    }

    private static func quote(_ v: String, into s: inout String) {
        s += "\""
        for u in v.unicodeScalars {
            switch u {
            case "\"": s += "\\\""
            case "\\": s += "\\\\"
            case "\n": s += "\\n"
            case "\r": s += "\\r"
            case "\t": s += "\\t"
            case "\u{08}": s += "\\b"
            case "\u{0C}": s += "\\f"
            default:
                if u.value < 0x20 { s += String(format: "\\u%04x", u.value) } else { s.unicodeScalars.append(u) }
            }
        }
        s += "\""
    }
}

/// The edits DevDeck makes to the desk file. Each takes the file's bytes and returns new bytes.
enum DeskEdit {
    /// Info used when a ticket has to be created in a release or put back in the backlog.
    struct TicketInfo { var title: String?; var jiraStatus: String?; var url: String? }

    struct MissingRelease: Error, LocalizedError {
        let id: String
        var errorDescription: String? { "Release \(id) isn't in the desk file any more." }
    }

    /// Puts `keys` in release `target` (nil: in no release). Records move whole, so nothing is lost:
    /// a release ticket keeps its PRs, checks, notes, status and branch; a backlog item moving into a
    /// release leaves the backlog (the backlog is "not in a release") and takes its fields along; a key
    /// taken out of every release goes back to the backlog with its whole record. A key the desk has
    /// never seen gets a new record from `info`.
    static func moveTickets(_ data: Data, keys: [String], to target: String?, info: (String) -> TicketInfo, now: Date = Date()) throws -> Data {
        var root = try DeskJSON.parse(data)
        var releases = root["releases"]?.arrayValue ?? []
        var backlog = root["backlog"]?.arrayValue ?? []
        if let target, !releases.contains(where: { $0["id"]?.stringValue == target }) { throw MissingRelease(id: target) }
        for key in keys {
            var record: DeskJSON?
            for r in releases.indices {
                guard var tickets = releases[r]["tickets"]?.arrayValue,
                      let i = tickets.firstIndex(where: { $0["key"]?.stringValue == key }) else { continue }
                if releases[r]["id"]?.stringValue == target { continue }   // already there: keep it in place
                let removed = tickets.remove(at: i)
                record = record ?? removed
                releases[r]["tickets"] = .array(tickets)
            }
            if let target, let r = releases.firstIndex(where: { $0["id"]?.stringValue == target }) {
                var tickets = releases[r]["tickets"]?.arrayValue ?? []
                if !tickets.contains(where: { $0["key"]?.stringValue == key }) {
                    let fromBacklog = backlog.firstIndex { $0["key"]?.stringValue == key }.map { backlog.remove(at: $0) }
                    tickets.append(record ?? fromBacklog ?? newTicket(key, info(key)))
                    releases[r]["tickets"] = .array(tickets)
                }
            } else if target == nil, !backlog.contains(where: { $0["key"]?.stringValue == key }), let record {
                backlog.append(record)
            }
        }
        root["releases"] = .array(releases)
        if root["backlog"] != nil || !backlog.isEmpty { root["backlog"] = .array(backlog) }
        root["exportedAt"] = .string(stamp(now))
        return root.serialized()
    }

    /// Sets (or with nil, clears) one field of each key's `testing` record.
    static func setTesting(_ data: Data, keys: [String], field: String, value: String?, now: Date = Date()) throws -> Data {
        var root = try DeskJSON.parse(data)
        var testing = root["testing"] ?? .object([])
        for key in keys {
            var t = testing[key] ?? .object([])
            t[field] = value.map(DeskJSON.string)
            testing[key] = t
        }
        root["testing"] = testing
        root["exportedAt"] = .string(stamp(now))
        return root.serialized()
    }

    /// Adds mark `id` to each key's list in `marks` (or removes it); a key left with none is dropped.
    static func setMark(_ data: Data, id: String, on: Bool, keys: [String], now: Date = Date()) throws -> Data {
        var root = try DeskJSON.parse(data)
        var marks = root["marks"] ?? .object([])
        for key in keys {
            var ids: [DeskJSON] = { if case .array(let a) = marks[key] ?? .array([]) { return a }; return [] }()
            ids.removeAll { $0 == .string(id) }
            if on { ids.append(.string(id)) }
            marks[key] = ids.isEmpty ? nil : .array(ids)
        }
        root["marks"] = marks
        root["exportedAt"] = .string(stamp(now))
        return root.serialized()
    }

    /// Adds a mark definition, or renames / recolours the one with this id.
    static func saveMarkDef(_ data: Data, id: String, name: String, color: String, now: Date = Date()) throws -> Data {
        var root = try DeskJSON.parse(data)
        var defs: [DeskJSON] = { if case .array(let a) = root["markDefs"] ?? .array([]) { return a }; return [] }()
        let def = DeskJSON.object([("id", .string(id)), ("name", .string(name)), ("color", .string(color))])
        if let i = defs.firstIndex(where: { $0["id"] == .string(id) }) { defs[i] = def } else { defs.append(def) }
        root["markDefs"] = .array(defs)
        root["exportedAt"] = .string(stamp(now))
        return root.serialized()
    }

    /// Removes a mark definition and the mark from every ticket.
    static func deleteMarkDef(_ data: Data, id: String, now: Date = Date()) throws -> Data {
        var root = try DeskJSON.parse(data)
        if case .array(var defs) = root["markDefs"] ?? .array([]) {
            defs.removeAll { $0["id"] == .string(id) }
            root["markDefs"] = .array(defs)
        }
        if case .object(let kv) = root["marks"] ?? .object([]) {
            root["marks"] = .object(kv.compactMap { key, v in
                guard case .array(var ids) = v else { return (key, v) }
                ids.removeAll { $0 == .string(id) }
                return ids.isEmpty ? nil : (key, .array(ids))
            })
        }
        root["exportedAt"] = .string(stamp(now))
        return root.serialized()
    }

    private static func newTicket(_ key: String, _ i: TicketInfo) -> DeskJSON {
        var t = DeskJSON.object([("key", .string(key))])
        t["title"] = i.title.map(DeskJSON.string)
        t["jiraStatus"] = i.jiraStatus.map(DeskJSON.string)
        t["url"] = i.url.map(DeskJSON.string)
        return t
    }

    static func stamp(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: d)
    }
}
