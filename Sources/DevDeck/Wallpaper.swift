import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// An image laid over the main window, picked in Settings › Appearance. Images live in
/// `~/.config/devdeck/wallpapers/` (never in the repo). It is blended rather than placed behind the panes:
/// multiply in light mode, screen in dark mode, so dark text stays dark and light text stays light.
enum Wallpaper {
    static let key = "appearance.wallpaper", strengthKey = "appearance.wallpaperStrength", blurKey = "appearance.wallpaperBlur"
    static let defaultStrength = 0.35

    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/devdeck/wallpapers", isDirectory: true)
    }

    static let imageTypes: Set<String> = ["jpg", "jpeg", "png", "heic", "webp", "tiff", "gif"]

    /// Image files in the folder, by name.
    static func files(in dir: URL = folder) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.filter { !$0.hasPrefix(".") && imageTypes.contains(($0 as NSString).pathExtension.lowercased()) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// A name for `source` inside `dir` that doesn't overwrite another file.
    static func freeName(for source: URL, in dir: URL = folder) -> String {
        let ext = source.pathExtension, base = source.deletingPathExtension().lastPathComponent
        var name = source.lastPathComponent, n = 2
        while FileManager.default.fileExists(atPath: dir.appendingPathComponent(name).path) {
            name = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"; n += 1
        }
        return name
    }

    /// Copies a chosen image into the folder and returns its name there.
    static func add(_ source: URL) -> String? {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = freeName(for: source)
        do { try fm.copyItem(at: source, to: folder.appendingPathComponent(name)); return name } catch { return nil }
    }

    private static var cache: [String: NSImage] = [:]
    /// Full image, loaded once per file.
    static func image(_ name: String) -> NSImage? {
        if let i = cache[name] { return i }
        guard let i = NSImage(contentsOf: folder.appendingPathComponent(name)) else { return nil }
        cache[name] = i
        return i
    }
}

/// The blended wallpaper layer for the main window. Never takes clicks.
struct WallpaperLayer: View {
    @AppStorage(Wallpaper.key) private var name = ""
    @AppStorage(Wallpaper.strengthKey) private var strength = Wallpaper.defaultStrength
    @AppStorage(Wallpaper.blurKey) private var blur = 0.0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if !name.isEmpty, let img = Wallpaper.image(name) {
            GeometryReader { g in
                Image(nsImage: img)
                    .resizable().scaledToFill()
                    .frame(width: g.size.width, height: g.size.height)
                    .blur(radius: blur, opaque: true)
                    .clipped()
            }
            .opacity(strength)
            .blendMode(scheme == .dark ? .screen : .multiply)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Settings › Appearance › Wallpaper: thumbnails of the folder's images, plus strength and blur.
struct WallpaperPicker: View {
    @AppStorage(Wallpaper.key) private var name = ""
    @AppStorage(Wallpaper.strengthKey) private var strength = Wallpaper.defaultStrength
    @AppStorage(Wallpaper.blurKey) private var blur = 0.0
    @State private var files = Wallpaper.files()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                tile(nil)
                ForEach(files, id: \.self) { tile($0) }
            }
            HStack {
                Button("Add Image…") { pick() }
                Button("Open Folder") {
                    try? FileManager.default.createDirectory(at: Wallpaper.folder, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(Wallpaper.folder)
                }
                Button("Refresh") { files = Wallpaper.files() }
            }
            if !name.isEmpty {
                LabeledContent("Strength") { Slider(value: $strength, in: 0.1...0.8) }
                LabeledContent("Blur") { Slider(value: $blur, in: 0...30) }
            }
        }
        .onAppear { files = Wallpaper.files() }
    }

    private func tile(_ file: String?) -> some View {
        let on = (file ?? "") == name
        return Button { name = file ?? "" } label: {
            ZStack {
                if let file, let img = Wallpaper.image(file) {
                    Image(nsImage: img).resizable().scaledToFill()
                } else {
                    Text("None").font(.system(size: 11)).foregroundStyle(Theme.ink2)
                }
            }
            .frame(height: 56).frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Theme.accent : Theme.sep, lineWidth: on ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(file ?? "No wallpaper")
        .accessibilityLabel(file.map { "Wallpaper \($0)" } ?? "No wallpaper")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func pick() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        var last: String?
        for url in panel.urls { last = Wallpaper.add(url) ?? last }
        files = Wallpaper.files()
        if let last { name = last }
    }
}
