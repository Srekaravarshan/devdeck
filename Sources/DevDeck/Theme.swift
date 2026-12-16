import AppKit
import SwiftUI

// MARK: - Palettes and appearance

/// Colour palette, picked in Settings › Appearance. `standard` is hand-tuned token by token; the rest are
/// generated from a small `ThemeSeed` per mode (see `ThemeTokens`) and can show artwork (see `ThemeArt`).
enum Palette: String, CaseIterable, Identifiable {
    case standard
    case graffiti, blueprint, terminal, confetti, galaxy, japan, tokyo, paris, anime, thunder, kimono, racing, tanjiro, gta
    var id: String { rawValue }
    var title: String {
        switch self {
        case .standard: "Default"
        case .gta: "GTA"
        default: rawValue.capitalized
        }
    }
    static let key = "appearance.palette"
    private static let override = ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT_COLORS"].flatMap(Palette.init(rawValue:))
    /// Read on every colour resolve, straight from the saved setting (UserDefaults keeps it in memory),
    /// so a view rebuilt right after the Settings picker changes already draws in the new palette.
    static var current: Palette {
        override ?? Palette(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .standard
    }

    /// Preview chips for the Settings picker (light mode): background, sidebar, accent, a few status hues, text.
    var chips: [UInt32] {
        switch self {
        case .standard: return [0xFFFFFF, 0xF7F7F5, 0x2383E2, 0x4F9768, 0xD9730D, 0xE03E3E, 0x37352F]
        default:
            let s = ThemeSeed.seeds[self]!.light
            return [s.page, s.side, s.accent, s.green, s.orange, s.red, s.ink]
        }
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
        // Debug snapshots: DEVDECK_SNAPSHOT_COLORS=<theme> overrides the setting without saving it,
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
    @AppStorage(ThemeArt.revisionKey) private var artRevision = 0

    func body(content: Content) -> some View {
        content
            .id("\(palette)|\(artRevision)")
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
    /// `t`: the token in `ThemeTokens`, for the generated themes.
    /// `frosted`: turns half see-through (`ThemeArt.frostAlpha`) while the theme's photo is behind the window, so cards
    /// and bars sit lightly on the tinted panels.
    fileprivate init(light: UInt32, dark: UInt32, _ t: KeyPath<ThemeTokens, UInt32>, frosted: Bool = false) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let a: CGFloat = frosted && ThemeArt.photoActive ? ThemeArt.frostAlpha : 1
            switch Palette.current {
            case .standard: return nsColor(isDark ? dark : light, a)
            case let p: return nsColor(ThemeTokens.of(p, dark: isDark)[keyPath: t], a)
            }
        })
    }

    fileprivate init(lightA: UInt32, _ la: CGFloat, darkA: UInt32, _ da: CGFloat,
                     _ t: KeyPath<ThemeTokens, UInt32>) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let a = isDark ? da : la
            switch Palette.current {
            case .standard: return nsColor(isDark ? darkA : lightA, a)
            case let p: return nsColor(ThemeTokens.of(p, dark: isDark)[keyPath: t], a)
            }
        })
    }
}

enum Theme {
    static let ink = Color(light: 0x37352F, dark: 0xE3E3E1, \.ink)
    static let ink2 = Color(light: 0x6F6E69, dark: 0x9B9B98, \.ink2)
    static let ink3 = Color(light: 0xADACA8, dark: 0x5A5A58, \.ink3)
    static let group = Color(light: 0xFBFBFA, dark: 0x1D1D1D, \.group, frosted: true)
    static let log = Color(light: 0xFBFBFA, dark: 0x161616, \.log)
    static let fill = Color(light: 0xEFEFED, dark: 0x2A2A2A, \.fill, frosted: true)
    static let stderr = Color(light: 0xB35A11, dark: 0xEBA867, \.stderr)
    static let red = Color(light: 0xE03E3E, dark: 0xE5554F, \.red)

    // v2 design tokens (component sheet, DevDeck v2)
    static let page = Color(light: 0xFCFCFB, dark: 0x1B1B1B, \.page, frosted: true)
    /// The page colour, never see-through (the tint over a theme photo).
    static let pageSolid = Color(light: 0xFCFCFB, dark: 0x1B1B1B, \.page)
    static let side = Color(light: 0xEAF0F4, dark: 0x20272E, \.side, frosted: true)
    /// The sidebar colour, never see-through (the sidebar panel's tint over a theme photo).
    static let sideSolid = Color(light: 0xEAF0F4, dark: 0x20272E, \.side)
    /// Background of the main pages: the page colour, or clear when the theme's photo shows blurred behind them.
    static var pane: Color { ThemeArt.photoActive ? .clear : page }
    /// Cards that used the system control colour: unchanged normally, frosted page colour over a theme photo.
    static var card: Color { ThemeArt.photoActive ? page : Color(nsColor: .controlBackgroundColor) }
    /// Pages that used the system window colour: unchanged normally, clear over a theme photo.
    static var window: Color { ThemeArt.photoActive ? .clear : Color(nsColor: .windowBackgroundColor) }
    /// The far-left icon rail: the sidebar colour pushed further toward the accent.
    static let rail = Color(light: 0xD7E6F2, dark: 0x213447, \.rail, frosted: true)
    static let code = Color(light: 0xF7F6F3, dark: 0x232323, \.code, frosted: true)
    static let menu = Color(light: 0xFFFFFF, dark: 0x252525, \.menu)
    static let ctl = Color(light: 0xFFFFFF, dark: 0x252525, \.ctl)
    static let accent = Color(light: 0x2383E2, dark: 0x2383E2, \.accent)
    static let accentInk = Color(light: 0x1C6CC4, dark: 0x5CA3EE, \.accentInk)
    static let green = Color(light: 0x4F9768, dark: 0x4DAB76, \.green)
    static let orange = Color(light: 0xD9730D, dark: 0xE08A3C, \.orange)
    static let blue = Color(light: 0x2E7CD6, dark: 0x4A94E5, \.blue)
    static let grey = Color(light: 0x9B9A97, dark: 0x7F7F7D, \.grey)
    /// Hairlines and tints, as opacity over ink (rgba in the design).
    static let sep = Color(lightA: 0x37352F, 0.09, darkA: 0xFFFFFF, 0.08, \.sep)
    static let sep2 = Color(lightA: 0x37352F, 0.16, darkA: 0xFFFFFF, 0.14, \.sep2)
    static let hover = Color(lightA: 0x37352F, 0.06, darkA: 0xFFFFFF, 0.055, \.hover)
    static let sel = Color(lightA: 0x37352F, 0.08, darkA: 0xFFFFFF, 0.085, \.sel)
    static let seg = Color(lightA: 0x37352F, 0.06, darkA: 0xFFFFFF, 0.055, \.seg)
    static let ctlBorder = Color(lightA: 0x37352F, 0.16, darkA: 0xFFFFFF, 0.13, \.ctlBorder)
    static let accentBg = Color(lightA: 0x2383E2, 0.08, darkA: 0x2383E2, 0.15, \.accentBg)
    static let scrim = Color(lightA: 0x0F0F0F, 0.12, darkA: 0x000000, 0.4, \.scrim)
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

    static let green = Tag(fill: Color(light: 0xE6F1E8, dark: 0x1F2E25, \.greenFill),
                           ink: Color(light: 0x2B6B3F, dark: 0x7CC497, \.greenInk))
    static let orange = Tag(fill: Color(light: 0xFAEDE0, dark: 0x362818, \.orangeFill),
                            ink: Color(light: 0x8C4A12, dark: 0xEBA867, \.orangeInk))
    static let red = Tag(fill: Color(light: 0xFCE8E6, dark: 0x3A1F1D, \.redFill),
                         ink: Color(light: 0xA8302A, dark: 0xF08A84, \.redInk))
    static let blue = Tag(fill: Color(light: 0xE5EFF9, dark: 0x1C2A3A, \.blueFill),
                          ink: Color(light: 0x1F5E9E, dark: 0x7DB3EE, \.blueInk))
    static let grey = Tag(fill: Color(light: 0xEFEFED, dark: 0x2A2A2A, \.greyFill),
                          ink: Color(light: 0x5F5E5A, dark: 0xA9A9A6, \.greyInk))
    static let yellow = Tag(fill: Color(light: 0xFBF3D5, dark: 0x332C14, \.yellowFill),
                            ink: Color(light: 0x7A5D00, dark: 0xE3C65E, \.yellowInk))
    static let purple = Tag(fill: Color(light: 0xF0E9F8, dark: 0x2B2236, \.purpleFill),
                            ink: Color(light: 0x6440A0, dark: 0xC3A4EE, \.purpleInk))
    static let pink = Tag(fill: Color(light: 0xFBE8F1, dark: 0x382030, \.pinkFill),
                          ink: Color(light: 0x9C2E66, dark: 0xF09AC4, \.pinkInk))
}

// MARK: - Generated themes

/// The few colours a generated theme is made from, per mode.
struct ThemeSeed {
    var page, side, ink, accent: UInt32
    var green, orange, red, blue, yellow, purple, pink, grey: UInt32

    static var seeds: [Palette: (light: ThemeSeed, dark: ThemeSeed)] { extraSeeds }
}

/// The colours a background photo gives its theme: its overall tone and its most vivid colour.
struct PhotoColors {
    var average: UInt32, vivid: UInt32

    init(average: UInt32, vivid: UInt32) { self.average = average; self.vivid = vivid }

    /// Samples the photo at 96×96: the mean colour, and its most vivid colour (the hue bucket with the most
    /// bright, saturated pixels, averaged over them, so one stray pixel doesn't win).
    init?(_ image: NSImage) {
        let n = 96
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        image.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
        NSGraphicsContext.restoreGraphicsState()
        var sum = (0.0, 0.0, 0.0), count = 0.0
        var buckets = [Int: (r: Double, g: Double, b: Double, w: Double)]()
        for y in 0..<n { for x in 0..<n {
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), c.alphaComponent > 0.5 else { continue }
            let r = Double(c.redComponent), g = Double(c.greenComponent), b = Double(c.blueComponent)
            sum.0 += r; sum.1 += g; sum.2 += b; count += 1
            var h: CGFloat = 0, sat: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
            c.getHue(&h, saturation: &sat, brightness: &v, alpha: &a)
            // Only bright, strongly coloured pixels vote, so dark or greyish areas don't mute the pick.
            guard sat > 0.35, v > 0.45 else { continue }
            let w = Double(sat * v * v)
            let k = Int(h * 12) % 12
            let o = buckets[k] ?? (0, 0, 0, 0)
            buckets[k] = (o.r + r * w, o.g + g * w, o.b + b * w, o.w + w)
        } }
        guard count > 0 else { return nil }
        func hex(_ r: Double, _ g: Double, _ b: Double) -> UInt32 {
            func c(_ v: Double) -> UInt32 { UInt32(max(0, min(255, (v * 255).rounded()))) }
            return c(r) << 16 | c(g) << 8 | c(b)
        }
        average = hex(sum.0 / count, sum.1 / count, sum.2 / count)
        if let best = buckets.values.max(by: { $0.w < $1.w }) {
            vivid = hex(best.r / best.w, best.g / best.w, best.b / best.w)
        } else { vivid = average }
    }
}

extension ThemeSeed {
    /// This seed recoloured from a photo: page and sidebar lean toward the photo's tone, the accent becomes its
    /// most vivid colour, darkened (light mode) or lightened (dark mode) until it reads on the page (3:1).
    func tinted(by c: PhotoColors, dark d: Bool) -> ThemeSeed {
        var s = self
        s.page = Self.mix(page, c.average, d ? 0.12 : 0.07)
        s.side = Self.mix(side, c.average, d ? 0.2 : 0.14)
        var a = c.vivid, step = 0
        while Self.contrast(a, s.page) < 3, step < 20 { a = Self.mix(a, d ? 0xFFFFFF : 0x000000, 0.1); step += 1 }
        s.accent = a
        return s
    }

    static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
        func ch(_ v: UInt32, _ sh: UInt32) -> Double { Double((v >> sh) & 0xFF) }
        func m(_ sh: UInt32) -> UInt32 { UInt32((ch(a, sh) * (1 - t) + ch(b, sh) * t).rounded()) << sh }
        return m(16) | m(8) | m(0)
    }

    /// WCAG contrast ratio of two colours.
    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func lum(_ v: UInt32) -> Double {
            func ch(_ sh: UInt32) -> Double {
                let c = Double((v >> sh) & 0xFF) / 255
                return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * ch(16) + 0.7152 * ch(8) + 0.0722 * ch(0)
        }
        let x = lum(a), y = lum(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}

/// Every colour token of a generated theme, mixed from its seed. Built once per theme and mode.
struct ThemeTokens {
    var ink, ink2, ink3, group, log, fill, stderr, red: UInt32
    var page, side, rail, code, menu, ctl, accent, accentInk, green, orange, blue, grey: UInt32
    var sep, sep2, hover, sel, seg, ctlBorder, accentBg, scrim: UInt32
    var greenFill, greenInk, orangeFill, orangeInk, redFill, redInk, blueFill, blueInk: UInt32
    var greyFill, greyInk, yellowFill, yellowInk, purpleFill, purpleInk, pinkFill, pinkInk: UInt32

    init(_ s: ThemeSeed, dark d: Bool) {
        func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
            func ch(_ v: UInt32, _ sh: UInt32) -> Double { Double((v >> sh) & 0xFF) }
            func m(_ sh: UInt32) -> UInt32 { UInt32((ch(a, sh) * (1 - t) + ch(b, sh) * t).rounded()) << sh }
            return m(16) | m(8) | m(0)
        }
        let white: UInt32 = 0xFFFFFF
        ink = s.ink; ink2 = mix(s.ink, s.page, 0.40); ink3 = mix(s.ink, s.page, d ? 0.66 : 0.62)
        // Main pane a touch toward the sidebar; sidebar tinted with the accent; rail tinted more.
        page = mix(s.page, s.side, d ? 0.25 : 0.3); side = mix(s.side, s.accent, d ? 0.07 : 0.06)
        rail = mix(s.side, s.accent, d ? 0.2 : 0.15); group = mix(s.page, s.side, 0.5)
        log = d ? mix(s.page, 0x000000, 0.18) : group
        fill = mix(s.side, s.ink, d ? 0.08 : 0.06); code = mix(s.page, s.side, 0.75)
        menu = d ? mix(s.page, s.ink, 0.06) : s.page; ctl = d ? menu : mix(s.page, white, 0.5)
        accent = s.accent; accentInk = d ? mix(s.accent, white, 0.2) : mix(s.accent, s.ink, 0.2)
        green = s.green; orange = s.orange; red = s.red; blue = s.blue; grey = s.grey
        stderr = d ? mix(s.orange, white, 0.1) : mix(s.orange, s.ink, 0.2)
        sep = s.ink; sep2 = s.ink; hover = s.ink; seg = s.ink; ctlBorder = s.ink
        sel = s.accent; accentBg = s.accent; scrim = d ? 0x000000 : s.ink
        func fillOf(_ h: UInt32) -> UInt32 { mix(s.page, h, d ? 0.20 : 0.13) }
        func inkOf(_ h: UInt32) -> UInt32 { d ? mix(h, white, 0.22) : mix(h, s.ink, 0.30) }
        greenFill = fillOf(s.green); greenInk = inkOf(s.green)
        orangeFill = fillOf(s.orange); orangeInk = inkOf(s.orange)
        redFill = fillOf(s.red); redInk = inkOf(s.red)
        blueFill = fillOf(s.blue); blueInk = inkOf(s.blue)
        greyFill = fill; greyInk = mix(s.ink, s.page, 0.30)
        yellowFill = fillOf(s.yellow); yellowInk = inkOf(s.yellow)
        purpleFill = fillOf(s.purple); purpleInk = inkOf(s.purple)
        pinkFill = fillOf(s.pink); pinkInk = inkOf(s.pink)
    }

    private static let table: [Palette: (light: ThemeTokens, dark: ThemeTokens)] =
        ThemeSeed.seeds.mapValues { (ThemeTokens($0.light, dark: false), ThemeTokens($0.dark, dark: true)) }

    private static var photoMemo: [String: (light: ThemeTokens, dark: ThemeTokens)?] = [:]

    /// A theme's tokens. With a background photo, the theme takes its colours from the photo
    /// (`ThemeSeed.tinted`); memoised per theme and art change, since every colour resolve asks.
    static func of(_ p: Palette, dark: Bool) -> ThemeTokens {
        let base = table[p] ?? table[.galaxy]!
        let key = "\(p.rawValue)|\(UserDefaults.standard.integer(forKey: ThemeArt.revisionKey))"
        let photo: (light: ThemeTokens, dark: ThemeTokens)?
        if let m = photoMemo[key] { photo = m } else {
            let seeds = ThemeSeed.seeds[p] ?? ThemeSeed.seeds[.galaxy]!
            photo = ThemeArt.image(for: p, .background).flatMap(PhotoColors.init).map {
                (ThemeTokens(seeds.light.tinted(by: $0, dark: false), dark: false),
                 ThemeTokens(seeds.dark.tinted(by: $0, dark: true), dark: true))
            }
            photoMemo[key] = .some(photo)
        }
        let t = photo ?? base
        return dark ? t.dark : t.light
    }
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
