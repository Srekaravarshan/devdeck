import AppKit
import SwiftUI

// MARK: - Palettes and appearance

/// Colour palette, picked in Settings › Appearance. `dusk` is taken from the app icon:
/// peach and rose sky, sage and forest hills, a teal lake, warm cream paper.
enum Palette: String, CaseIterable, Identifiable {
    case standard, dusk
    var id: String { rawValue }
    var title: String { self == .standard ? "Default" : "Dusk" }
    static let key = "appearance.palette"
    private static let override = ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT_COLORS"].flatMap(Palette.init(rawValue:))
    /// Read on every colour resolve, straight from the saved setting (UserDefaults keeps it in memory),
    /// so a view rebuilt right after the Settings picker changes already draws in the new palette.
    static var current: Palette {
        override ?? Palette(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .standard
    }
}

/// Light / dark mode override, picked in Settings › Appearance.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    static let key = "appearance.mode"
}

@MainActor
enum Appearance {
    /// Applies the stored palette and mode. Call at launch and whenever Settings changes them.
    static func apply() {
        let d = UserDefaults.standard, env = ProcessInfo.processInfo.environment
        // Debug snapshots: DEVDECK_SNAPSHOT_COLORS=dusk|standard overrides the setting without saving it,
        // and DEVDECK_SNAPSHOT_APPEARANCE keeps control of light/dark.
        if env["DEVDECK_SNAPSHOT_APPEARANCE"] == nil {
            applyMode(AppearanceMode(rawValue: d.string(forKey: AppearanceMode.key) ?? "") ?? .system)
        }
        // Dynamic colours re-resolve on redraw; nudge every window so the new palette shows at once.
        for w in NSApp.windows { w.contentView?.needsDisplay = true; w.invalidateShadow() }
    }

    private static func applyMode(_ mode: AppearanceMode) {
        switch mode {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// Re-renders the view tree when the palette changes, and tints native controls with the palette's accent.
struct PaletteRoot: ViewModifier {
    @AppStorage(Palette.key) private var palette = Palette.standard.rawValue
    @AppStorage(AppearanceMode.key) private var mode = AppearanceMode.system.rawValue

    func body(content: Content) -> some View {
        content
            .id(palette)
            .tint(Theme.accent)
            .onAppear { Appearance.apply() }
            .onChange(of: palette) { Appearance.apply() }
            .onChange(of: mode) { Appearance.apply() }
    }
}

extension View {
    func paletteRoot() -> some View { modifier(PaletteRoot()) }
}

// MARK: - Tokens (palette × light / dark)

private func nsColor(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

extension Color {
    /// `dl` / `dd`: the Dusk palette's light and dark values (default palette when omitted).
    fileprivate init(light: UInt32, dark: UInt32, dl: UInt32? = nil, dd: UInt32? = nil) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let dusk = Palette.current == .dusk
            return nsColor(isDark ? (dusk ? dd ?? dark : dark) : (dusk ? dl ?? light : light))
        })
    }

    fileprivate init(lightA: UInt32, _ la: CGFloat, darkA: UInt32, _ da: CGFloat, dl: UInt32? = nil, dd: UInt32? = nil) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let dusk = Palette.current == .dusk
            return isDark ? nsColor(dusk ? dd ?? darkA : darkA, da) : nsColor(dusk ? dl ?? lightA : lightA, la)
        })
    }
}

enum Theme {
    static let ink = Color(light: 0x37352F, dark: 0xE3E3E1, dl: 0x2F3A33, dd: 0xEDE6DD)
    static let ink2 = Color(light: 0x6F6E69, dark: 0x9B9B98, dl: 0x6B6560, dd: 0xA8A69C)
    static let ink3 = Color(light: 0xADACA8, dark: 0x5A5A58, dl: 0xADA59C, dd: 0x606862)
    static let group = Color(light: 0xFBFBFA, dark: 0x1D1D1D, dl: 0xFBF5EF, dd: 0x1D2420)
    static let log = Color(light: 0xFBFBFA, dark: 0x161616, dl: 0xFBF5EF, dd: 0x161B18)
    static let fill = Color(light: 0xEFEFED, dark: 0x2A2A2A, dl: 0xF0E5DB, dd: 0x2C3530)
    static let stderr = Color(light: 0xB35A11, dark: 0xEBA867, dl: 0xB0603A, dd: 0xE7A27A)
    static let red = Color(light: 0xE03E3E, dark: 0xE5554F, dl: 0xC4525A, dd: 0xE07A7E)

    // v2 design tokens (component sheet, DevDeck v2)
    static let page = Color(light: 0xFFFFFF, dark: 0x191919, dl: 0xFFFBF6, dd: 0x1A201D)
    static let side = Color(light: 0xF7F7F5, dark: 0x202020, dl: 0xF6EDE4, dd: 0x1F2622)
    static let code = Color(light: 0xF7F6F3, dark: 0x232323, dl: 0xF5ECE3, dd: 0x232B27)
    static let menu = Color(light: 0xFFFFFF, dark: 0x252525, dl: 0xFFFBF6, dd: 0x252D29)
    static let ctl = Color(light: 0xFFFFFF, dark: 0x252525, dl: 0xFFFDF9, dd: 0x252D29)
    static let accent = Color(light: 0x2383E2, dark: 0x2383E2, dl: 0x4E7A66, dd: 0x7FA894)
    static let accentInk = Color(light: 0x1C6CC4, dark: 0x5CA3EE, dl: 0x3E6553, dd: 0x9CC2AE)
    static let green = Color(light: 0x4F9768, dark: 0x4DAB76, dl: 0x5E8A6E, dd: 0x7FB592)
    static let orange = Color(light: 0xD9730D, dark: 0xE08A3C, dl: 0xD9824F, dd: 0xE79A74)
    static let blue = Color(light: 0x2E7CD6, dark: 0x4A94E5, dl: 0x5E8C93, dd: 0x86B2B5)
    static let grey = Color(light: 0x9B9A97, dark: 0x7F7F7D, dl: 0xA39A92, dd: 0x868C86)
    /// Hairlines and tints, as opacity over ink (rgba in the design).
    static let sep = Color(lightA: 0x37352F, 0.09, darkA: 0xFFFFFF, 0.08, dl: 0x5B4636, dd: 0xEDE6DD)
    static let sep2 = Color(lightA: 0x37352F, 0.16, darkA: 0xFFFFFF, 0.14, dl: 0x5B4636, dd: 0xEDE6DD)
    static let hover = Color(lightA: 0x37352F, 0.06, darkA: 0xFFFFFF, 0.055, dl: 0x8A5A44, dd: 0xEDE6DD)
    static let sel = Color(lightA: 0x37352F, 0.08, darkA: 0xFFFFFF, 0.085, dl: 0x4E7A66, dd: 0x9CC2AE)
    static let seg = Color(lightA: 0x37352F, 0.06, darkA: 0xFFFFFF, 0.055, dl: 0x8A5A44, dd: 0xEDE6DD)
    static let ctlBorder = Color(lightA: 0x37352F, 0.16, darkA: 0xFFFFFF, 0.13, dl: 0x5B4636, dd: 0xEDE6DD)
    static let accentBg = Color(lightA: 0x2383E2, 0.08, darkA: 0x2383E2, 0.15, dl: 0x4E7A66, dd: 0x7FA894)
    static let scrim = Color(lightA: 0x0F0F0F, 0.12, darkA: 0x000000, 0.4, dl: 0x2F2620, dd: 0x000000)
}

/// Spacing scale: 4 · 6 · 8 · 10 · 12 · 16 · 20 · 28 · 40.
enum Space {
    static let xxs: CGFloat = 4, xs: CGFloat = 6, s: CGFloat = 8, sm: CGFloat = 10, m: CGFloat = 12
    static let l: CGFloat = 16, xl: CGFloat = 20, xxl: CGFloat = 28, xxxl: CGFloat = 40
}

/// Corner radii: tag/button 4 · card/menu 6 · window/sheet/popover 10.
enum Radius {
    static let tag: CGFloat = 4, card: CGFloat = 6, sheet: CGFloat = 10
}

/// Fixed heights from the sheet.
enum Metric {
    static let rowDense: CGFloat = 30, rowRich: CGFloat = 36, sidebarRow: CGFloat = 28
    static let topBar: CGFloat = 52, filterBar: CGFloat = 38, drawerStrip: CGFloat = 28
    static let tag: CGFloat = 20, smallButton: CGFloat = 22, button: CGFloat = 28
}

/// Type scale: body 13 · small 12 · caption 11 · rail 10 · title 13/600 · section 15/600 · doc title 32/700 · mono 11–12.
extension Font {
    static let dsBody = Font.system(size: 13)
    static let dsSmall = Font.system(size: 12)
    static let dsCaption = Font.system(size: 11)
    static let dsRail = Font.system(size: 10)
    static let dsTitle = Font.system(size: 13, weight: .semibold)
    static let dsSection = Font.system(size: 15, weight: .semibold)
    static let dsDocTitle = Font.system(size: 32, weight: .bold)
    static let dsMono = Font.system(size: 12, design: .monospaced)
    static let dsMonoSmall = Font.system(size: 11, design: .monospaced)
}

struct Tag {
    let fill: Color
    let ink: Color

    static let green = Tag(fill: Color(light: 0xE6F1E8, dark: 0x1F2E25, dl: 0xE4EDE5, dd: 0x22302A),
                           ink: Color(light: 0x2B6B3F, dark: 0x7CC497, dl: 0x3F6B52, dd: 0x93C4A6))
    static let orange = Tag(fill: Color(light: 0xFAEDE0, dark: 0x362818, dl: 0xF9E6DA, dd: 0x3A2A22),
                            ink: Color(light: 0x8C4A12, dark: 0xEBA867, dl: 0x9A4E2C, dd: 0xEBA886))
    static let red = Tag(fill: Color(light: 0xFCE8E6, dark: 0x3A1F1D, dl: 0xF7E1E1, dd: 0x3C2427),
                         ink: Color(light: 0xA8302A, dark: 0xF08A84, dl: 0xA23E47, dd: 0xEE9499))
    static let blue = Tag(fill: Color(light: 0xE5EFF9, dark: 0x1C2A3A, dl: 0xE2EDEE, dd: 0x1F2F31),
                          ink: Color(light: 0x1F5E9E, dark: 0x7DB3EE, dl: 0x3D6A70, dd: 0x8DC0C4))
    static let grey = Tag(fill: Color(light: 0xEFEFED, dark: 0x2A2A2A, dl: 0xF0E8E0, dd: 0x2C3430),
                          ink: Color(light: 0x5F5E5A, dark: 0xA9A9A6, dl: 0x625C55, dd: 0xA9ADA6))
    static let yellow = Tag(fill: Color(light: 0xFBF3D5, dark: 0x332C14, dl: 0xFBEFD8, dd: 0x352E1C),
                            ink: Color(light: 0x7A5D00, dark: 0xE3C65E, dl: 0x80611F, dd: 0xE6C77E))
    static let purple = Tag(fill: Color(light: 0xF0E9F8, dark: 0x2B2236, dl: 0xF2E5EC, dd: 0x33242D),
                            ink: Color(light: 0x6440A0, dark: 0xC3A4EE, dl: 0x7E4A66, dd: 0xD9A6C2))
    static let pink = Tag(fill: Color(light: 0xFBE8F1, dark: 0x382030, dl: 0xF8E6E8, dd: 0x3A2429),
                          ink: Color(light: 0x9C2E66, dark: 0xF09AC4, dl: 0x9A4A58, dd: 0xEBA3AE))
}

// MARK: - Status

/// Shape + colour per state, so it reads in grayscale too.
extension ProbeResult.Kind {
    var glyph: String {
        switch self {
        case .running: "circle.fill"
        case .stopped: "circle"
        case .partial: "triangle.fill"
        case .error: "diamond.fill"
        case .elsewhere: "smallcircle.filled.circle"
        case .unknown: "circle.dashed"
        }
    }

    var tag: Tag {
        switch self {
        case .running: .green
        case .partial: .orange
        case .error: .red
        case .elsewhere: .blue
        case .stopped, .unknown: .grey
        }
    }

    var isUp: Bool { self == .running || self == .partial }
}

extension ActionStore {
    func kind(_ actionID: String) -> ProbeResult.Kind { probes[actionID]?.kind ?? .unknown }

    /// Short badge text: "Running", "AWS keys EXPIRED", "worktree2"…
    func badgeTitle(_ action: ActionDef) -> String {
        if let p = pending[action.id] { return p.label }
        let probe = probes[action.id]
        // Tools report a count or summary ("3 removable", "11/11 running") rather than a state.
        if action.command("start") == nil || action.command("stop") == nil, let detail = probe?.detail, !detail.isEmpty {
            return detail
        }
        switch probe?.kind ?? .unknown {
        case .running: return "Running"
        case .stopped: return "Stopped"
        case .partial: return probe.map { Self.reason($0.detail) } ?? "Partial"
        case .error: return "Error"
        case .unknown: return "Checking…"
        case .elsewhere: return otherCheckoutName(action)
        }
    }

    /// The part of a probe detail after "·", e.g. "app-v1 · AWS EXPIRED" → "AWS EXPIRED".
    static func reason(_ detail: String) -> String {
        let parts = detail.components(separatedBy: " · ")
        return parts.count > 1 ? parts.dropFirst().joined(separator: " · ") : (detail.isEmpty ? "Partial" : detail)
    }

    /// The checkout item the service is actually running from ("worktree2"), else the folder name.
    func otherCheckoutName(_ action: ActionDef) -> String {
        if let other = actions.first(where: { $0.baseID == action.baseID && $0.id != action.id && kind($0.id).isUp }),
           let viewID = other.viewID, let view = view(viewID) {
            return view.shortTitle
        }
        return probes[action.id]?.checkout.map { ($0 as NSString).lastPathComponent } ?? "another checkout"
    }

    func otherCheckoutView(_ action: ActionDef) -> ViewSpec? {
        actions.first { $0.baseID == action.baseID && $0.id != action.id && kind($0.id).isUp }
            .flatMap { $0.viewID }.flatMap { view($0) }
    }
}

struct StatusGlyph: View {
    let kind: ProbeResult.Kind
    var size: CGFloat = 8

    var body: some View {
        StateGlyph(shape: kind.shape, color: kind.glyphColor, size: size)
            .frame(width: size + 2, height: size + 2)
    }
}

struct StatusBadge: View {
    let kind: ProbeResult.Kind
    let title: String
    var help: String = ""
    /// A start/stop is in flight: spinner instead of the state glyph.
    var working = false

    var body: some View {
        let tag = working ? Tag.grey : kind.tag
        HStack(spacing: 5) {
            if working { ProgressView().controlSize(.mini) } else { StateGlyph(shape: kind.shape, color: kind.glyphColor, size: 8) }
            Text(title).lineLimit(1)
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(tag.ink)
        .padding(.horizontal, 7)
        .frame(height: 20)
        .background(tag.fill, in: .rect(cornerRadius: 4))
        .help(help.isEmpty ? title : help)
    }
}

struct RunStateLabel: View {
    let state: CommandRun.State
    var body: some View {
        switch state {
        case .running: Label("Running", systemImage: "circle.dotted").foregroundStyle(Tag.blue.ink)
        case .succeeded: Label("Succeeded", systemImage: "checkmark.circle.fill").foregroundStyle(Tag.green.ink)
        case .failed(let code): Label("Failed (exit \(code))", systemImage: "xmark.circle.fill").foregroundStyle(Tag.red.ink)
        case .cancelled: Label("Cancelled", systemImage: "slash.circle").foregroundStyle(Theme.ink2)
        }
    }
}

/// Small borderless icon button used in rows and toolbars.
struct IconButton: View {
    let systemImage: String
    let help: String
    var tint: Color = Theme.ink2
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).frame(width: 18, height: 18).contentShape(Rectangle())
        }
        // Native macOS accessory-bar style: highlights on hover and while pressed.
        .buttonStyle(.accessoryBarAction)
        .foregroundStyle(disabled ? Theme.ink3 : tint)
        .tooltip(help, disabled: disabled)
    }
}

extension Date {
    var clock: String { formatted(date: .omitted, time: .shortened) }
}

func elapsed(_ from: Date, _ to: Date) -> String {
    let s = Int(to.timeIntervalSince(from))
    if s < 60 { return "\(s)s" }
    if s < 3600 { return "\(s / 60)m \(s % 60)s" }
    return "\(s / 3600)h \(s % 3600 / 60)m"
}
