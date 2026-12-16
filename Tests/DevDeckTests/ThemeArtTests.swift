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

    @Test func setReplacesTheShownFileForTheTheme() throws {
        let d = try tempDir(), src = try tempDir()
        defer { try? FileManager.default.removeItem(at: d); try? FileManager.default.removeItem(at: src) }
        touch(d.appendingPathComponent("thunder.jpg")); touch(d.appendingPathComponent("thunder.png"))
        touch(d.appendingPathComponent("tokyo.jpg"))
        let pick = src.appendingPathComponent("my art.PNG"); touch(pick)
        #expect(ThemeArt.set(pick, for: .thunder, in: d))
        var isDir: ObjCBool = false
        let names = try FileManager.default.contentsOfDirectory(atPath: d.path)
            .filter { FileManager.default.fileExists(atPath: d.appendingPathComponent($0).path, isDirectory: &isDir) && !isDir.boolValue }
            .sorted()
        #expect(names == ["thunder.png", "tokyo.jpg"])
    }

    @Test func rejectsNonImages() throws {
        let d = try tempDir(); defer { try? FileManager.default.removeItem(at: d) }
        let txt = d.appendingPathComponent("notes.txt"); touch(txt)
        #expect(!ThemeArt.set(txt, for: .paris, in: d))
        #expect(ThemeArt.file(for: .paris, in: d) == nil)
    }

    @Test func panelTintFollowsImageButNeverGoesBare() {
        #expect(ThemeArt.panelTint(0.25) == 0.75)
        #expect(ThemeArt.panelTint(1) == 0.08)
        #expect(ThemeArt.panelTint(0) == 0.95)
    }

    @Test func tuningIsKeptPerThemeAndSurvivesReload() throws {
        let suite = "devdeck.tests.\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        let a = ArtSettings(defaults: d)
        a.set(\.blur, 4, for: .tokyo)
        a.set(\.image, 0.8, for: .paris)
        #expect(a.tuning(for: .tokyo).blur == 4)
        #expect(a.tuning(for: .tokyo).image == ThemeArt.defaultPhoto)
        #expect(a.tuning(for: .galaxy) == ArtTuning())
        let reloaded = ArtSettings(defaults: d)
        #expect(reloaded.tuning(for: .tokyo).blur == 4)
        #expect(reloaded.tuning(for: .paris).image == 0.8)
    }

    @Test func olderSavedTuningDecodesWithNewFieldDefaults() throws {
        let old = Data(#"{"image":0.7,"blur":5,"size":0.5,"opacity":0.8}"#.utf8)
        let t = try JSONDecoder().decode(ArtTuning.self, from: old)
        #expect(t.image == 0.7 && t.blur == 5)
        #expect(t.darkness == 0)
    }

    @Test func backgroundAndCharacterAreSeparateFiles() throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: d) }
        try Data().write(to: d.appendingPathComponent("thunder.jpg"))
        try Data().write(to: d.appendingPathComponent("thunder-character.png"))
        #expect(ThemeArt.file(for: .thunder, .background, in: d)?.lastPathComponent == "thunder.jpg")
        #expect(ThemeArt.file(for: .thunder, .character, in: d)?.lastPathComponent == "thunder-character.png")
        ThemeArt.remove(for: .thunder, .character, in: d)
        #expect(ThemeArt.file(for: .thunder, .character, in: d) == nil)
        #expect(ThemeArt.file(for: .thunder, .background, in: d) != nil)
    }

    @Test func choicesKeepEveryImageAndSelectSwapsTheShownOne() throws {
        let d = try tempDir(), src = try tempDir()
        defer { try? FileManager.default.removeItem(at: d); try? FileManager.default.removeItem(at: src) }
        try Data([1]).write(to: d.appendingPathComponent("tanjiro-character.png"))      // from before choices
        let a = src.appendingPathComponent("sword.png"); try Data([2]).write(to: a)
        let b = src.appendingPathComponent("bowl.png"); try Data([3]).write(to: b)
        #expect(ThemeArt.set(a, for: .tanjiro, .character, in: d))
        #expect(ThemeArt.set(b, for: .tanjiro, .character, in: d))
        let all = ThemeArt.choices(for: .tanjiro, .character, in: d)
        #expect(all.count == 3)                                                          // original + sword + bowl
        let shown = try #require(ThemeArt.file(for: .tanjiro, .character, in: d))
        #expect(try Data(contentsOf: shown) == Data([3]))
        let sword = try #require(all.first { $0.lastPathComponent == "sword.png" })
        #expect(ThemeArt.select(sword, for: .tanjiro, .character, in: d))
        #expect(try Data(contentsOf: try #require(ThemeArt.file(for: .tanjiro, .character, in: d))) == Data([2]))
        #expect(ThemeArt.selected(for: .tanjiro, .character, in: d)?.lastPathComponent == "sword.png")
        ThemeArt.remove(for: .tanjiro, .character, in: d)
        #expect(ThemeArt.choices(for: .tanjiro, .character, in: d).count == 2)
        #expect(ThemeArt.file(for: .tanjiro, .character, in: d) != nil)
    }
}
