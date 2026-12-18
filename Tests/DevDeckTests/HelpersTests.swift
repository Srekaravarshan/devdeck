import Foundation
import Testing
@testable import DevDeck

struct ColourParseTests {
    @Test func readsHexForms() {
        #expect(RGBA.parse("#1e90ff")?.hex == "#1E90FF")
        #expect(RGBA.parse("1E90FF")?.hex == "#1E90FF")
        #expect(RGBA.parse("0x1e90ff")?.hex == "#1E90FF")
        #expect(RGBA.parse("#abc")?.hex == "#AABBCC")
        #expect(RGBA.parse("#1e90ff80")?.rgbaString == "rgba(30, 144, 255, 0.5)")
        #expect(RGBA.parse("#ggg") == nil)
        #expect(RGBA.parse("") == nil)
    }

    @Test func readsRgbAndHsl() {
        #expect(RGBA.parse("rgb(30, 144, 255)")?.hex == "#1E90FF")
        #expect(RGBA.parse("rgba(30 144 255 / 50%)")?.a == 0.5)
        #expect(RGBA.parse("30, 144, 255")?.hex == "#1E90FF")
        #expect(RGBA.parse("hsl(0, 100%, 50%)")?.hex == "#FF0000")
        #expect(RGBA.parse("hsl(120deg 100% 25%)")?.hex == "#008000")
        #expect(RGBA.parse("rgb(300, 0, 0)") == nil)
    }

    @Test func writesFormats() {
        let c = RGBA(hex: 0x1E90FF)
        #expect(c.rgbString == "rgb(30, 144, 255)")
        #expect(c.hslString == "hsl(210, 100%, 56%)")
        #expect(RGBA(hex: 0x808080).hslString == "hsl(0, 0%, 50%)")
        // Round trip through HSL stays on the same 8-bit colour.
        for hex: UInt32 in [0x000000, 0xFFFFFF, 0x3B82F6, 0xE11D48, 0x10B981, 0x7C3AED] {
            let c = RGBA(hex: hex), h = c.hsl
            #expect(RGBA.fromHSL(h: h.h, s: h.s / 100, l: h.l / 100).rgb24 == hex)
        }
    }
}

struct GitChangeTests {
    @Test func parsesPorcelainV2() {
        let out = [
            "# branch.oid abc", "# branch.head feature/x",
            "1 .M N... 100644 100644 100644 aaa bbb src/app file.js",
            "1 A. N... 000000 100644 100644 000 ccc new.txt",
            "1 .M S.M. 160000 160000 160000 ddd ddd server/db-models",
            "2 R. N... 100644 100644 100644 eee eee R100 b.txt", "a.txt",
            "u UU N... 100644 100644 100644 100644 f1 f2 f3 conflict.js",
            "? package-lock.json",
            "! ignored.log",
        ].joined(separator: "\0") + "\0"
        let c = GitChange.parse(out)
        #expect(GitChange.branch(out) == "feature/x")
        #expect(c.map(\.path) == ["src/app file.js", "new.txt", "server/db-models", "b.txt", "conflict.js", "package-lock.json"])
        #expect(c.map(\.letter) == ["M", "A", "M", "R", "U", "?"])
        #expect(c[2].isSubmodule && !c[0].isSubmodule)
        #expect(c[3].origPath == "a.txt")
        #expect(c[5].isPackage && !c[0].isPackage)
        #expect(c[1].staged && !c[0].staged)
    }

    @Test func discardsInATempRepo() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("devdeck-git-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        func git(_ a: String...) { _ = runGitCode(dir, ["-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false"] + a, locks: true) }
        func write(_ name: String, _ text: String) throws { try text.write(toFile: (dir as NSString).appendingPathComponent(name), atomically: true, encoding: .utf8) }
        git("init", "-q")
        try write("keep.txt", "one")
        try write(".gitignore", "ignored.log\n")
        git("add", "."); git("commit", "-qm", "init")

        try write("keep.txt", "changed")
        try write("new.txt", "new")
        try write("staged.txt", "staged"); git("add", "staged.txt")
        try write("ignored.log", "stay")

        let changes = GitChange.parse(runGit(dir, ["status", "--porcelain=v2", "-z"]))
        #expect(Set(changes.map(\.path)) == ["keep.txt", "new.txt", "staged.txt"])
        #expect(discardGitChanges(dir, changes) == "")
        #expect(GitChange.parse(runGit(dir, ["status", "--porcelain=v2", "-z"])).isEmpty)
        #expect(try String(contentsOfFile: (dir as NSString).appendingPathComponent("keep.txt"), encoding: .utf8) == "one")
        #expect(FileManager.default.fileExists(atPath: (dir as NSString).appendingPathComponent("ignored.log")))
    }
}
