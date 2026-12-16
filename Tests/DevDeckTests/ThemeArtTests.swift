import Foundation
import Testing
@testable import DevDeck

/// Theme-art file handling, on a temporary folder (never ~/.config/devdeck/theme-art).
struct ThemeArtTests {
    private func tempDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("devdeck-art-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private func touch(_ u: URL) { FileManager.default.createFile(atPath: u.path, contents: Data([1])) }

    @Test func findsTheFileNamedAfterTheThemePngFirst() throws {
        let d = try tempDir(); defer { try? FileManager.default.removeItem(at: d) }
        #expect(ThemeArt.file(for: .tokyo, in: d) == nil)
        touch(d.appendingPathComponent("tokyo.jpg"))
        #expect(ThemeArt.file(for: .tokyo, in: d)?.lastPathComponent == "tokyo.jpg")
        touch(d.appendingPathComponent("tokyo.png"))
        #expect(ThemeArt.file(for: .tokyo, in: d)?.lastPathComponent == "tokyo.png")
        #expect(ThemeArt.file(for: .paris, in: d) == nil)
    }

    @Test func setReplacesEveryEarlierFileForTheTheme() throws {
        let d = try tempDir(), src = try tempDir()
        defer { try? FileManager.default.removeItem(at: d); try? FileManager.default.removeItem(at: src) }
        touch(d.appendingPathComponent("thunder.jpg")); touch(d.appendingPathComponent("thunder.png"))
        touch(d.appendingPathComponent("tokyo.jpg"))
        let pick = src.appendingPathComponent("my art.PNG"); touch(pick)
        #expect(ThemeArt.set(pick, for: .thunder, in: d))
        let names = try FileManager.default.contentsOfDirectory(atPath: d.path).sorted()
        #expect(names == ["thunder.png", "tokyo.jpg"])
    }

    @Test func rejectsNonImages() throws {
        let d = try tempDir(); defer { try? FileManager.default.removeItem(at: d) }
        let txt = d.appendingPathComponent("notes.txt"); touch(txt)
        #expect(!ThemeArt.set(txt, for: .paris, in: d))
        #expect(ThemeArt.file(for: .paris, in: d) == nil)
    }

    @Test func defaultsSitOnTheSettingsSteps() {
        #expect(ThemeArt.steps.contains(ThemeArt.defaultPhoto))
        #expect(ThemeArt.steps.contains(ThemeArt.defaultOpacity))
        #expect(ThemeArt.steps.contains(ThemeArt.defaultBlur / ThemeArt.maxBlur))
    }
}
