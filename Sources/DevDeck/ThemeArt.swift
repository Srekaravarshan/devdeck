import AppKit
import SwiftUI

/// The two pictures a theme can have: a background photo behind the whole window, and a character
/// (a transparent PNG) standing at the bottom of the sidebar. A theme can have either, both or neither.
enum ArtKind: String, CaseIterable {
    case background, character
    /// File-name suffix after the theme name: `tokyo.jpg`, `thunder-character.png`.
    var suffix: String { self == .background ? "" : "-character" }
    var title: String { self == .background ? "Background" : "Character" }
}

/// Artwork for a theme, in `~/.config/devdeck/theme-art/` (never in the repo): `<theme>.<ext>` is the background
/// photo, blurred behind the window; `<theme>-character.<ext>` the character at the bottom of the sidebar.
enum ThemeArt {
    /// Bumped whenever an image is added or removed, so the window rebuilds.
    static let revisionKey = "appearance.artRevision"
    static let defaultSize = 0.6, defaultOpacity = 1.0, defaultBlur = 10.0, defaultPhoto = 0.25
    /// Blur at 100 %, in points.
    static let maxBlur = 40.0
    static let imageTypes = ["png", "jpg", "jpeg", "heic", "webp", "tiff", "gif"]

    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/devdeck/theme-art", isDirectory: true)
    }

    /// A theme's art file of one kind in `dir`, PNG first.
    static func file(for p: Palette, _ kind: ArtKind = .background, in dir: URL = folder) -> URL? {
        for ext in imageTypes {
            let u = dir.appendingPathComponent("\(p.rawValue)\(kind.suffix).\(ext)")
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        return nil
    }

    // Every image a theme has had of a kind is kept in `<theme>/<kind>/` (its choices); the chosen one is also
    // copied to the flat `<theme><suffix>.<ext>` file the app draws, and named in `<theme>/<kind>/.selected`.

    static func library(for p: Palette, _ kind: ArtKind, in dir: URL = folder) -> URL {
        dir.appendingPathComponent(p.rawValue, isDirectory: true).appendingPathComponent(kind.rawValue, isDirectory: true)
    }

    /// The theme's choices of one kind, oldest first. A flat file from before choices existed is adopted
    /// into the library first, so it stays selectable.
    static func choices(for p: Palette, _ kind: ArtKind, in dir: URL = folder) -> [URL] {
        let lib = library(for: p, kind, in: dir), fm = FileManager.default
        if selected(for: p, kind, in: dir) == nil, let flat = file(for: p, kind, in: dir) {
            try? fm.createDirectory(at: lib, withIntermediateDirectories: true)
            let copy = lib.appendingPathComponent("original.\(flat.pathExtension.lowercased())")
            if (try? fm.copyItem(at: flat, to: copy)) != nil { writeSelected(copy, p, kind, dir) }
        }
        let items = (try? fm.contentsOfDirectory(at: lib, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return items.filter { imageTypes.contains($0.pathExtension.lowercased()) }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                return da == db ? a.lastPathComponent < b.lastPathComponent : da < db
            }
    }

    /// The chosen library image, if any.
    static func selected(for p: Palette, _ kind: ArtKind, in dir: URL = folder) -> URL? {
        let marker = library(for: p, kind, in: dir).appendingPathComponent(".selected")
        guard let name = try? String(contentsOf: marker, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else { return nil }
        let u = library(for: p, kind, in: dir).appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    private static func writeSelected(_ u: URL, _ p: Palette, _ kind: ArtKind, _ dir: URL) {
        try? u.lastPathComponent.write(to: library(for: p, kind, in: dir).appendingPathComponent(".selected"),
                                       atomically: true, encoding: .utf8)
    }

    /// Makes a library image the one the theme shows.
    @discardableResult
    static func select(_ choice: URL, for p: Palette, _ kind: ArtKind, in dir: URL = folder) -> Bool {
        let fm = FileManager.default, ext = choice.pathExtension.lowercased()
        let tmp = dir.appendingPathComponent(".\(UUID().uuidString).\(ext)")
        do { try fm.copyItem(at: choice, to: tmp) } catch { return false }
        while let u = file(for: p, kind, in: dir), (try? fm.removeItem(at: u)) != nil {}
        do { try fm.moveItem(at: tmp, to: dir.appendingPathComponent("\(p.rawValue)\(kind.suffix).\(ext)")) } catch { return false }
        writeSelected(choice, p, kind, dir)
        changed(dir)
        return true
    }

    /// Adds `source` to the theme's choices and shows it.
    @discardableResult
    static func set(_ source: URL, for p: Palette, _ kind: ArtKind = .background, in dir: URL = folder) -> Bool {
        let fm = FileManager.default
        let ext = source.pathExtension.lowercased()
        guard imageTypes.contains(ext) else { return false }
        _ = choices(for: p, kind, in: dir)          // adopt an older flat file before it's replaced
        let lib = library(for: p, kind, in: dir)
        try? fm.createDirectory(at: lib, withIntermediateDirectories: true)
        let base = source.deletingPathExtension().lastPathComponent
        var dest = lib.appendingPathComponent("\(base).\(ext)"), n = 2
        while fm.fileExists(atPath: dest.path) { dest = lib.appendingPathComponent("\(base) \(n).\(ext)"); n += 1 }
        do { try fm.copyItem(at: source, to: dest) } catch { return false }
        return select(dest, for: p, kind, in: dir)
    }

    /// Deletes the chosen image from the theme's choices; the newest remaining one is shown, or none.
    static func remove(for p: Palette, _ kind: ArtKind = .background, in dir: URL = folder) {
        let fm = FileManager.default
        if let sel = selected(for: p, kind, in: dir) { try? fm.removeItem(at: sel) }
        while let u = file(for: p, kind, in: dir), (try? fm.removeItem(at: u)) != nil {}
        try? fm.removeItem(at: library(for: p, kind, in: dir).appendingPathComponent(".selected"))
        let rest = ((try? fm.contentsOfDirectory(at: library(for: p, kind, in: dir), includingPropertiesForKeys: nil)) ?? [])
            .filter { imageTypes.contains($0.pathExtension.lowercased()) }
        if let next = rest.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }).last {
            select(next, for: p, kind, in: dir)
        } else { changed(dir) }
    }

    private static var cache: [String: NSImage] = [:]
    static func image(for p: Palette, _ kind: ArtKind = .background) -> NSImage? {
        guard let u = file(for: p, kind) else { return nil }
        let k = u.path + "|\((try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0)"
        if let i = cache[k] { return i }
        guard let i = NSImage(contentsOf: u) else { return nil }
        cache[k] = i
        return i
    }

    /// The current theme's character, standing at the bottom of the sidebar.
    static var character: NSImage? { image(for: .current, .character) }
    /// The current theme's background photo, behind the whole window.
    static var photo: NSImage? { image(for: .current, .background) }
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
    /// How opaque cards, bars and the rail stay over a photo theme's tinted panels.
    static let frostAlpha: CGFloat = 0.45
    /// The panels' tint over the photo for an Image setting (0…1): more image, less tint; never fully bare.
    static func panelTint(_ image: Double) -> Double { min(max(1 - image, 0.08), 0.95) }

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

/// Image, blur, size and opacity for one theme's art.
struct ArtTuning: Codable, Equatable {
    var image = ThemeArt.defaultPhoto, blur = ThemeArt.defaultBlur
    var size = ThemeArt.defaultSize, opacity = ThemeArt.defaultOpacity
    /// How much the photo is darkened, 0 (as is) … 0.9.
    var darkness = 0.0

    init() {}
    /// Settings saved before a field existed decode with that field's default.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ArtTuning()
        image = try c.decodeIfPresent(Double.self, forKey: .image) ?? d.image
        blur = try c.decodeIfPresent(Double.self, forKey: .blur) ?? d.blur
        size = try c.decodeIfPresent(Double.self, forKey: .size) ?? d.size
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? d.opacity
        darkness = try c.decodeIfPresent(Double.self, forKey: .darkness) ?? d.darkness
    }
}

/// Each theme's own art tuning, kept in UserDefaults (`appearance.artTuning`, JSON keyed by theme), so switching
/// away and back brings a theme's settings back. A theme never tuned starts from the defaults.
final class ArtSettings: ObservableObject {
    static let shared = ArtSettings()
    static let key = "appearance.artTuning"
    private let defaults: UserDefaults
    @Published private(set) var all: [String: ArtTuning]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        all = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: ArtTuning].self, from: $0) } ?? [:]
    }

    func tuning(for p: Palette) -> ArtTuning { all[p.rawValue] ?? ArtTuning() }
    var current: ArtTuning { tuning(for: .current) }

    func set<V>(_ path: WritableKeyPath<ArtTuning, V>, _ value: V, for p: Palette) {
        var t = tuning(for: p)
        t[keyPath: path] = value
        all[p.rawValue] = t
        if let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: Self.key) }
    }

    /// A binding to one setting of one theme, for the Settings sliders.
    func binding(_ path: WritableKeyPath<ArtTuning, Double>, for p: Palette) -> Binding<Double> {
        Binding(get: { self.tuning(for: p)[keyPath: path] }, set: { self.set(path, $0, for: p) })
    }
}

/// A character cut-out at the bottom of the sidebar list, nudged right so it leans on the window edge. Never takes clicks.
struct ThemeArtLayer: View {
    @AppStorage(Palette.key) private var palette = Palette.standard.rawValue
    @AppStorage(ThemeArt.revisionKey) private var revision = 0
    @ObservedObject private var art = ArtSettings.shared

    var body: some View {
        let size = art.current.size, opacity = art.current.opacity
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

/// The window background behind the panels: the theme's photo, blurred, or the rail colour.
struct PhotoBackdrop: View {
    @AppStorage(Palette.key) private var palette = Palette.standard.rawValue
    @AppStorage(ThemeArt.revisionKey) private var revision = 0
    @ObservedObject private var art = ArtSettings.shared

    var body: some View {
        let blur = art.current.blur, darkness = art.current.darkness
        GeometryReader { g in
            ZStack {
                Theme.rail
                if let img = ThemeArt.photo {
                    Image(nsImage: img).resizable().scaledToFill()
                        .frame(width: g.size.width, height: g.size.height)
                        .clipped()
                        .blur(radius: blur, opaque: true)
                    Color.black.opacity(darkness)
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
    @ObservedObject private var art = ArtSettings.shared

    var body: some View {
        let p = Palette(rawValue: palette) ?? .standard
        VStack(alignment: .leading, spacing: 16) {
            slot(.background, p)
            choiceStrip(.background, p)
            if ThemeArt.image(for: p, .background) != nil {
                percentSlider("Image", art.binding(\.image, for: p), 0.05...1)
                percentSlider("Blur", Binding(get: { art.tuning(for: p).blur / ThemeArt.maxBlur },
                                                set: { art.set(\.blur, $0 * ThemeArt.maxBlur, for: p) }), 0...1)
                percentSlider("Darkness", art.binding(\.darkness, for: p), 0...0.9)
                Text("Image: how much of the photo shows through the panels (lower is easier to read).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            slot(.character, p)
            choiceStrip(.character, p)
            if ThemeArt.image(for: p, .character) != nil {
                LabeledContent("Size") { Slider(value: art.binding(\.size, for: p), in: 0.3...1) }
                percentSlider("Opacity", art.binding(\.opacity, for: p), 0.1...1)
            }
        }
        .id(revision)
    }

    /// When a theme has more than one image of a kind: their thumbnails as a radio list; click one to show it.
    @ViewBuilder private func choiceStrip(_ kind: ArtKind, _ p: Palette) -> some View {
        let items = ThemeArt.choices(for: p, kind)
        if items.count > 1 {
            let sel = ThemeArt.selected(for: p, kind)?.standardizedFileURL
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(items, id: \.self) { u in
                        let on = u.standardizedFileURL == sel
                        Button { ThemeArt.select(u, for: p, kind) } label: {
                            VStack(spacing: 4) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 6).fill(Theme.pageSolid)
                                    if let img = NSImage(contentsOf: u) { Image(nsImage: img).resizable().scaledToFit().padding(3) }
                                }
                                .frame(width: 76, height: 52)
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Theme.accent : Theme.sep, lineWidth: on ? 2 : 1))
                                Image(systemName: on ? "largecircle.fill.circle" : "circle")
                                    .foregroundStyle(on ? Theme.accent : Theme.ink3)
                            }
                        }
                        .buttonStyle(.plain)
                        .help(u.deletingPathExtension().lastPathComponent)
                        .accessibilityLabel("\(kind.title) \(u.deletingPathExtension().lastPathComponent)")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    /// One picture slot: thumbnail, what it does, Choose / Change, Remove, Open Folder.
    private func slot(_ kind: ArtKind, _ p: Palette) -> some View {
        let img = ThemeArt.image(for: p, kind)
        return HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Theme.pageSolid)
                if let img { Image(nsImage: img).resizable().scaledToFit().padding(4) }
                else { Text("None").font(.system(size: 11)).foregroundStyle(Theme.ink3) }
            }
            .frame(width: 120, height: 72)
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.sep))
            VStack(alignment: .leading, spacing: 6) {
                Text(kind.title).font(.headline)
                Text(kind == .background ? "Blurred behind the whole window." : "Stands at the bottom of the sidebar. A transparent PNG works best.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(img == nil ? "Choose…" : "Add…") { pick(p, kind) }
                    if img != nil { Button("Remove") { ThemeArt.remove(for: p, kind) } }
                    Button("Open Folder") {
                        try? FileManager.default.createDirectory(at: ThemeArt.folder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(ThemeArt.folder)
                    }
                }
            }
        }
    }

    /// A slider with its value as a percentage beside it.
    private func percentSlider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: value, in: range)
                Text("\(Int((value.wrappedValue * 100).rounded()))%").monospacedDigit().frame(width: 40, alignment: .trailing)
            }
        }
    }

    private func pick(_ p: Palette, _ kind: ArtKind) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = kind == .background ? "Pick a background photo for the \(p.title) theme."
                                            : "Pick a character for the \(p.title) theme. A transparent PNG works best."
        if panel.runModal() == .OK, let u = panel.url { ThemeArt.set(u, for: p, kind) }
    }
}
