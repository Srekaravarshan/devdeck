import AppKit
import SwiftUI

/// Artwork for a theme. A transparent PNG (a cut-out character) stands at the bottom of the sidebar, behind the
/// rows; a photo fills the main pane, blurred and tinted with the theme's page colour, behind the pages.
/// One image per theme in `~/.config/devdeck/theme-art/`, named after the theme (`tokyo.jpg`, `thunder.png`…);
/// never in the repo.
enum ThemeArt {
    static let sizeKey = "appearance.artSize", opacityKey = "appearance.artOpacity"
    static let blurKey = "appearance.artBlur", photoKey = "appearance.artPhotoStrength"
    /// Bumped whenever an image is added or removed, so the window rebuilds.
    static let revisionKey = "appearance.artRevision"
    static let defaultSize = 0.6, defaultOpacity = 1.0, defaultBlur = 10.0, defaultPhoto = 0.25
    /// The steps Settings offers for image strength, opacity and blur: 25, 50, 75 and 100 %.
    static let steps = [0.25, 0.5, 0.75, 1.0]
    /// Blur at 100 %, in points.
    static let maxBlur = 40.0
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

    /// The current theme's art when it's a character cut-out (has transparency).
    static var character: NSImage? { image(for: .current).flatMap { hasAlpha($0) ? $0 : nil } }
    /// The current theme's art when it's a photo (no transparency).
    static var photo: NSImage? { image(for: .current).flatMap { hasAlpha($0) ? nil : $0 } }
    private static var memo: (key: String, value: Bool)?
    /// Whether a photo sits behind the window (pages go clear, surfaces frosted). Memoised per theme and
    /// art change, since every colour resolve asks.
    static var photoActive: Bool {
        let k = "\(Palette.current.rawValue)|\(UserDefaults.standard.integer(forKey: revisionKey))"
        if let m = memo, m.key == k { return m.value }
        let v = photo != nil
        memo = (k, v)
        return v
    }
    /// How opaque frosted surfaces stay over a photo: the Photo slider's inverse.
    static var frostAlpha: CGFloat {
        let d = UserDefaults.standard
        let strength = d.object(forKey: photoKey) == nil ? defaultPhoto : d.double(forKey: photoKey)
        return CGFloat(min(max(1 - strength, 0.08), 0.9))
    }

    static func hasAlpha(_ i: NSImage) -> Bool {
        i.representations.contains { ($0 as? NSBitmapImageRep)?.hasAlpha ?? $0.hasAlpha }
    }

    /// Only the real folder touches settings (tests use a temporary one and must not write UserDefaults).
    private static func changed(_ dir: URL) {
        cache.removeAll(); memo = nil
        guard dir.standardizedFileURL == folder.standardizedFileURL else { return }
        let d = UserDefaults.standard
        d.set(d.integer(forKey: revisionKey) + 1, forKey: revisionKey)
    }
}

/// A character cut-out at the bottom of the sidebar list, nudged right so it leans on the window edge. Never takes clicks.
struct ThemeArtLayer: View {
    @AppStorage(Palette.key) private var palette = Palette.standard.rawValue
    @AppStorage(ThemeArt.revisionKey) private var revision = 0
    @AppStorage(ThemeArt.sizeKey) private var size = ThemeArt.defaultSize
    @AppStorage(ThemeArt.opacityKey) private var opacity = ThemeArt.defaultOpacity

    var body: some View {
        if let img = ThemeArt.character {
            GeometryReader { g in
                Image(nsImage: img).resizable().scaledToFit()
                    .frame(maxWidth: g.size.width * 1.15, maxHeight: g.size.height * size, alignment: .bottomTrailing)
                    .offset(x: g.size.width * 0.12)
                    .opacity(opacity)
                    .frame(width: g.size.width, height: g.size.height, alignment: .bottomTrailing)
            }
            .clipped()
            .id("\(palette)|\(revision)")
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// The photo theme's photo, blurred, filling the whole window once. The panels on top tint it.
struct PhotoBackdrop: View {
    @AppStorage(Palette.key) private var palette = Palette.standard.rawValue
    @AppStorage(ThemeArt.revisionKey) private var revision = 0
    @AppStorage(ThemeArt.blurKey) private var blur = ThemeArt.defaultBlur

    var body: some View {
        GeometryReader { g in
            ZStack {
                Theme.pageSolid
                if let img = ThemeArt.photo {
                    Image(nsImage: img).resizable().scaledToFill()
                        .frame(width: g.size.width, height: g.size.height)
                        .clipped()
                        .blur(radius: blur, opaque: true)
                }
            }
        }
        .id("\(palette)|\(revision)")
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Settings › Appearance › Theme art, for the theme picked above.
struct ThemeArtPicker: View {
    @AppStorage(Palette.key) private var palette = Palette.standard.rawValue
    @AppStorage(ThemeArt.revisionKey) private var revision = 0
    @AppStorage(ThemeArt.sizeKey) private var size = ThemeArt.defaultSize
    @AppStorage(ThemeArt.opacityKey) private var opacity = ThemeArt.defaultOpacity
    @AppStorage(ThemeArt.blurKey) private var blur = ThemeArt.defaultBlur
    @AppStorage(ThemeArt.photoKey) private var strength = ThemeArt.defaultPhoto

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
            if let img, ThemeArt.hasAlpha(img) {
                Text("Character: stands at the bottom of the sidebar.").font(.caption).foregroundStyle(.secondary)
                LabeledContent("Size") { Slider(value: $size, in: 0.3...1) }
                percent("Opacity", $opacity)
            } else if img != nil {
                Text("Photo: fills the main pane, blurred.").font(.caption).foregroundStyle(.secondary)
                percent("Image", $strength)
                Picker("Blur", selection: $blur) {
                    Text("Off").tag(0.0)
                    ForEach(ThemeArt.steps, id: \.self) { v in Text("\(Int(v * 100))%").tag(v * ThemeArt.maxBlur) }
                }
                .pickerStyle(.segmented)
                Text("Image: how much of the photo shows through the panels (lower is easier to read).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .id(revision)
    }

    /// A 25 / 50 / 75 / 100 % segmented choice; a value saved between steps snaps to the nearest one.
    private func percent(_ title: String, _ value: Binding<Double>) -> some View {
        let snapped = Binding<Double>(
            get: { ThemeArt.steps.min { abs($0 - value.wrappedValue) < abs($1 - value.wrappedValue) } ?? 1 },
            set: { value.wrappedValue = $0 })
        return Picker(title, selection: snapped) {
            ForEach(ThemeArt.steps, id: \.self) { v in Text("\(Int(v * 100))%").tag(v) }
        }
        .pickerStyle(.segmented)
    }

    private func pick(_ p: Palette) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Pick art for the \(p.title) theme. A transparent PNG works best."
        if panel.runModal() == .OK, let u = panel.url { ThemeArt.set(u, for: p) }
    }
}
