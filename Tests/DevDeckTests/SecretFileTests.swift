import Foundation
import Testing
@testable import DevDeck

/// The secret store writes to a temporary folder here, never to the real ~/.config/devdeck/secrets.
@Suite(.serialized) struct SecretFileTests {
    private func withTempDir(_ body: (URL) throws -> Void) rethrows {
        let saved = SecretFile.directory
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("devdeck-secrets-\(UUID().uuidString)")
        SecretFile.directory = dir
        defer { SecretFile.directory = saved; try? FileManager.default.removeItem(at: dir) }
        try body(dir)
    }

    private func mode(_ path: String) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions]) as? NSNumber)?.intValue ?? -1
    }

    @Test func writeThenReadRoundTrips() throws {
        try withTempDir { _ in
            #expect(SecretFile.read("k") == nil)
            #expect(SecretFile.write("abc123", name: "k"))
            #expect(SecretFile.read("k") == "abc123")
            #expect(SecretFile.exists("k"))
        }
    }

    @Test func folderIs0700AndFileIs0600() throws {
        try withTempDir { dir in
            #expect(SecretFile.write("v", name: "k"))
            #expect(mode(dir.path) == 0o700)
            #expect(mode(SecretFile.url("k").path) == 0o600)
        }
    }

    @Test func overwriteKeepsOnlyTheNewValueAndNoTempFiles() throws {
        try withTempDir { dir in
            #expect(SecretFile.write("old", name: "k"))
            #expect(SecretFile.write("new", name: "k"))
            #expect(SecretFile.read("k") == "new")
            let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            #expect(names == ["k"])
        }
    }

    @Test func whitespaceIsTrimmedAndBlankCountsAsMissing() throws {
        try withTempDir { _ in
            #expect(SecretFile.write("  tok\n", name: "k"))
            #expect(SecretFile.read("k") == "tok")
            #expect(SecretFile.write(" \n", name: "blank"))
            #expect(SecretFile.read("blank") == nil)
        }
    }

    @Test func deleteRemovesTheFile() throws {
        try withTempDir { _ in
            #expect(SecretFile.write("v", name: "k"))
            SecretFile.delete("k")
            #expect(!SecretFile.exists("k"))
        }
    }
}
