import AppKit
import SwiftUI

/// Artwork for a theme, drawn at the bottom of the sidebar's page list, behind the rows.
/// One image per theme in `~/.config/devdeck/theme-art/`, named after the theme (`tokyo.jpg`, `thunder.png`…);
/// never in the repo. A transparent PNG (a cut-out character, say) sits on the sidebar as is; a photo
/// fades into it from the top.
enum ThemeArt {
    static let sizeKey = "appearance.artSize", opacityKey = "appearance.artOpacity"
    /// Bumped whenever an image is added or removed, so the window rebuilds.
    static let revisionKey = "appearance.artRevision"
    static let defaultSize = 0.4, defaultOpacity = 0.9
    static let imageTypes = ["png", "jpg", "jpeg", "heic", "webp", "tiff", "gif"]

    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/devdeck/theme-art", isDirectory: true)
    }

    /// The art file for a theme: `<theme>.<ext>` in `dir`, PNG first.
    static func file(for p: Palette, in dir: URL = folder) -> URL? {
        for ext in imageTypes {
            let u = dir.appendingPathComponent("\(p.rawValue).\(ext)")
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        return nil
    }

    /// Makes `source` the theme's art, replacing any earlier file for it.
    @discardableResult
    static func set(_ source: URL, for p: Palette, in dir: URL = folder) -> Bool {
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let ext = source.pathExtension.lowercased()
        guard imageTypes.contains(ext) else { return false }
        let tmp = dir.appendingPathComponent(".\(UUID().uuidString).\(ext)")
        do { try fm.copyItem(at: source, to: tmp) } catch { return false }
        remove(for: p, in: dir)
        do { try fm.moveItem(at: tmp, to: dir.appendingPathComponent("\(p.rawValue).\(ext)")) } catch { return false }
        changed(dir)
        return true
    }

    static func remove(for p: Palette, in dir: URL = folder) {
        while let u = file(for: p, in: dir), (try? FileManager.default.removeItem(at: u)) != nil {}
        changed(dir)
    }

    private static var cache: [String: NSImage] = [:]
    static func image(for p: Palette) -> NSImage? {
        guard let u = file(for: p) else { return nil }
        let k = u.path + "|\((try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0)"
        if let i = cache[k] { return i }
        guard let i = NSImage(contentsOf: u) else { return nil }
        cache[k] = i
        return i
    }

    static func hasAlpha(_ i: NSImage) -> Bool {
        i.representations.contains { ($0 as? NSBitmapImageRep)?.hasAlpha ?? $0.hasAlpha }
    }

    /// Only the real folder touches settings (tests use a temporary one and must not write UserDefaults).
    private static func changed(_ dir: URL) {
        cache.removeAll()
        guard dir.standardizedFileURL == folder.standardizedFileURL else { return }
        let d = UserDefaults.standard
        d.set(d.integer(forKey: revisionKey) + 1, forKey: revisionKey)
    }
}

/// The current theme's art, anchored to the bottom of the sidebar list. Never takes clicks.
struct ThemeArtLayer: View {
    @AppStorage(Palette.key) private var palette = Palette.standard.rawValue
    @AppStorage(ThemeArt.revisionKey) private var revision = 0
    @AppStorage(ThemeArt.sizeKey) private var size = ThemeArt.defaultSize
    @AppStorage(ThemeArt.opacityKey) private var opacity = ThemeArt.defaultOpacity

    var body: some View {
        if let img = ThemeArt.image(for: Palette(rawValue: palette) ?? .standard) {
            GeometryReader { g in
                let art = Image(nsImage: img).resizable().scaledToFit()
                    .frame(maxWidth: g.size.width, maxHeight: g.size.height * size, alignment: .bottom)
                Group {
                    if ThemeArt.hasAlpha(img) {
                        art
                    } else {
                        // Photos: fade in from the top so they melt into the sidebar.
                        art.mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.45)],
                                                startPoint: .top, endPoint: .bottom))
                    }
                }
                .opacity(opacity)
                .frame(width: g.size.width, height: g.size.height, alignment: .bottom)
            }
            .id(revision)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Settings › Appearance › Theme art, for the theme picked above.
struct ThemeArtPicker: View {
    @AppStorage(Palette.key) private var palette = Palette.standard.rawValue
    @AppStorage(ThemeArt.revisionKey) private var revision = 0
    @AppStorage(ThemeArt.sizeKey) private var size = ThemeArt.defaultSize
    @AppStorage(ThemeArt.opacityKey) private var opacity = ThemeArt.defaultOpacity

    var body: some View {
        let p = Palette(rawValue: palette) ?? .standard
        let img = ThemeArt.image(for: p)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(Theme.page)
                    if let img { Image(nsImage: img).resizable().scaledToFit().padding(4) }
                    else { Text("No art").font(.system(size: 11)).foregroundStyle(Theme.ink3) }
                }
                .frame(width: 120, height: 72)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.sep))
                VStack(alignment: .leading, spacing: 6) {
                    Button(img == nil ? "Choose Image…" : "Change Image…") { pick(p) }
                    HStack {
                        if img != nil { Button("Remove") { ThemeArt.remove(for: p) } }
                        Button("Open Folder") {
                            try? FileManager.default.createDirectory(at: ThemeArt.folder, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(ThemeArt.folder)
                        }
                    }
                }
            }
            if img != nil {
                LabeledContent("Size") { Slider(value: $size, in: 0.25...0.9) }
                LabeledContent("Opacity") { Slider(value: $opacity, in: 0.2...1) }
            }
        }
        .id(revision)
    }

    private func pick(_ p: Palette) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Pick art for the \(p.title) theme. A transparent PNG works best."
        if panel.runModal() == .OK, let u = panel.url { ThemeArt.set(u, for: p) }
    }
}
