import Foundation
import Testing
@testable import DevDeck

/// Wallpaper folder helpers, on a temporary folder (never ~/.config/devdeck/wallpapers).
struct WallpaperTests {
    private func tempDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("devdeck-wp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func listsOnlyImagesSortedNaturally() throws {
        let d = try tempDir(); defer { try? FileManager.default.removeItem(at: d) }
        for n in ["b10.jpg", "b2.PNG", "notes.txt", ".hidden.jpg", "a.webp"] {
            FileManager.default.createFile(atPath: d.appendingPathComponent(n).path, contents: Data())
        }
        #expect(Wallpaper.files(in: d) == ["a.webp", "b2.PNG", "b10.jpg"])
    }

    @Test func freeNameNeverOverwrites() throws {
        let d = try tempDir(); defer { try? FileManager.default.removeItem(at: d) }
        let src = URL(fileURLWithPath: "/somewhere/tokyo.jpg")
        #expect(Wallpaper.freeName(for: src, in: d) == "tokyo.jpg")
        FileManager.default.createFile(atPath: d.appendingPathComponent("tokyo.jpg").path, contents: Data())
        #expect(Wallpaper.freeName(for: src, in: d) == "tokyo 2.jpg")
        FileManager.default.createFile(atPath: d.appendingPathComponent("tokyo 2.jpg").path, contents: Data())
        #expect(Wallpaper.freeName(for: src, in: d) == "tokyo 3.jpg")
    }
}
