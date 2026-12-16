import AppKit
import SwiftUI

// MARK: - Palettes and appearance

/// Colour palette, picked in Settings › Appearance. `standard` and `dusk` are hand-tuned token by token
/// (`dusk` comes from the app icon: peach and rose sky, sage hills, a teal lake, cream paper). The rest are
/// generated from a small `ThemeSeed` per mode, see `ThemeTokens`.
enum Palette: String, CaseIterable, Identifiable {
    case standard, dusk, ocean, forest, sakura, lavender, sandstone, mint, ember, nord, solarized
    case midnight, sunset, citrus, ruby, cobalt, sepia, mono, neon, aqua, slate, olive, peach, aurora, coffee
    // Themes with a pattern drawn over the window (see `Decor`).
    case graffiti, blueprint, terminal, confetti, galaxy
    var id: String { rawValue }
    var title: String { self == .standard ? "Default" : rawValue.capitalized }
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
        case .dusk: return [0xFFFBF6, 0xF7C59F, 0xEFA48B, 0xC98E95, 0x7E8C7A, 0x4E7A66, 0x2F3A33]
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
    /// Draw the theme's pattern (graffiti, blueprint grid…) over this window.
    var decor = false

    func body(content: Content) -> some View {
        content
            .overlay { if decor, let d = Palette(rawValue: palette)?.decor { DecorLayer(decor: d).allowsHitTesting(false) } }
            .id(palette)
            .tint(Theme.accent)
            .onAppear { Appearance.apply() }
            .onChange(of: palette) { Appearance.apply() }
            .onChange(of: mode) { Appearance.apply() }
    }
}

extension View {
    func paletteRoot(decor: Bool = false) -> some View { modifier(PaletteRoot(decor: decor)) }
}

// MARK: - Tokens (palette × light / dark)

private func nsColor(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

extension Color {
    /// `dl` / `dd`: Dusk's light and dark values (the default palette's when omitted).
    /// `t`: the token in `ThemeTokens`, for the generated themes.
    fileprivate init(light: UInt32, dark: UInt32, dl: UInt32? = nil, dd: UInt32? = nil, _ t: KeyPath<ThemeTokens, UInt32>) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            switch Palette.current {
            case .standard: return nsColor(isDark ? dark : light)
            case .dusk: return nsColor(isDark ? dd ?? dark : dl ?? light)
            case let p: return nsColor(ThemeTokens.of(p, dark: isDark)[keyPath: t])
            }
        })
    }

    fileprivate init(lightA: UInt32, _ la: CGFloat, darkA: UInt32, _ da: CGFloat, dl: UInt32? = nil, dd: UInt32? = nil,
                     _ t: KeyPath<ThemeTokens, UInt32>) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let a = isDark ? da : la
            switch Palette.current {
            case .standard: return nsColor(isDark ? darkA : lightA, a)
            case .dusk: return nsColor(isDark ? dd ?? darkA : dl ?? lightA, a)
            case let p: return nsColor(ThemeTokens.of(p, dark: isDark)[keyPath: t], a)
            }
        })
    }
}

enum Theme {
    static let ink = Color(light: 0x37352F, dark: 0xE3E3E1, dl: 0x2F3A33, dd: 0xEDE6DD, \.ink)
    static let ink2 = Color(light: 0x6F6E69, dark: 0x9B9B98, dl: 0x6B6560, dd: 0xA8A69C, \.ink2)
    static let ink3 = Color(light: 0xADACA8, dark: 0x5A5A58, dl: 0xADA59C, dd: 0x606862, \.ink3)
    static let group = Color(light: 0xFBFBFA, dark: 0x1D1D1D, dl: 0xFBF5EF, dd: 0x1D2420, \.group)
    static let log = Color(light: 0xFBFBFA, dark: 0x161616, dl: 0xFBF5EF, dd: 0x161B18, \.log)
    static let fill = Color(light: 0xEFEFED, dark: 0x2A2A2A, dl: 0xF0E5DB, dd: 0x2C3530, \.fill)
    static let stderr = Color(light: 0xB35A11, dark: 0xEBA867, dl: 0xB0603A, dd: 0xE7A27A, \.stderr)
    static let red = Color(light: 0xE03E3E, dark: 0xE5554F, dl: 0xC4525A, dd: 0xE07A7E, \.red)

    // v2 design tokens (component sheet, DevDeck v2)
    static let page = Color(light: 0xFCFCFB, dark: 0x1B1B1B, dl: 0xFCF7F1, dd: 0x1B221E, \.page)
    static let side = Color(light: 0xEAF0F4, dark: 0x20272E, dl: 0xECE6DC, dd: 0x262F2A, \.side)
    /// The far-left icon rail: the sidebar colour pushed further toward the accent.
    static let rail = Color(light: 0xD7E6F2, dark: 0x213447, dl: 0xDDDCD1, dd: 0x324039, \.rail)
    static let code = Color(light: 0xF7F6F3, dark: 0x232323, dl: 0xF5ECE3, dd: 0x232B27, \.code)
    static let menu = Color(light: 0xFFFFFF, dark: 0x252525, dl: 0xFFFBF6, dd: 0x252D29, \.menu)
    static let ctl = Color(light: 0xFFFFFF, dark: 0x252525, dl: 0xFFFDF9, dd: 0x252D29, \.ctl)
    static let accent = Color(light: 0x2383E2, dark: 0x2383E2, dl: 0x4E7A66, dd: 0x7FA894, \.accent)
    static let accentInk = Color(light: 0x1C6CC4, dark: 0x5CA3EE, dl: 0x3E6553, dd: 0x9CC2AE, \.accentInk)
    static let green = Color(light: 0x4F9768, dark: 0x4DAB76, dl: 0x5E8A6E, dd: 0x7FB592, \.green)
    static let orange = Color(light: 0xD9730D, dark: 0xE08A3C, dl: 0xD9824F, dd: 0xE79A74, \.orange)
    static let blue = Color(light: 0x2E7CD6, dark: 0x4A94E5, dl: 0x5E8C93, dd: 0x86B2B5, \.blue)
    static let grey = Color(light: 0x9B9A97, dark: 0x7F7F7D, dl: 0xA39A92, dd: 0x868C86, \.grey)
    /// Hairlines and tints, as opacity over ink (rgba in the design).
    static let sep = Color(lightA: 0x37352F, 0.09, darkA: 0xFFFFFF, 0.08, dl: 0x5B4636, dd: 0xEDE6DD, \.sep)
    static let sep2 = Color(lightA: 0x37352F, 0.16, darkA: 0xFFFFFF, 0.14, dl: 0x5B4636, dd: 0xEDE6DD, \.sep2)
    static let hover = Color(lightA: 0x37352F, 0.06, darkA: 0xFFFFFF, 0.055, dl: 0x8A5A44, dd: 0xEDE6DD, \.hover)
    static let sel = Color(lightA: 0x37352F, 0.08, darkA: 0xFFFFFF, 0.085, dl: 0x4E7A66, dd: 0x9CC2AE, \.sel)
    static let seg = Color(lightA: 0x37352F, 0.06, darkA: 0xFFFFFF, 0.055, dl: 0x8A5A44, dd: 0xEDE6DD, \.seg)
    static let ctlBorder = Color(lightA: 0x37352F, 0.16, darkA: 0xFFFFFF, 0.13, dl: 0x5B4636, dd: 0xEDE6DD, \.ctlBorder)
    static let accentBg = Color(lightA: 0x2383E2, 0.08, darkA: 0x2383E2, 0.15, dl: 0x4E7A66, dd: 0x7FA894, \.accentBg)
    static let scrim = Color(lightA: 0x0F0F0F, 0.12, darkA: 0x000000, 0.4, dl: 0x2F2620, dd: 0x000000, \.scrim)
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

    static let green = Tag(fill: Color(light: 0xE6F1E8, dark: 0x1F2E25, dl: 0xE4EDE5, dd: 0x22302A, \.greenFill),
                           ink: Color(light: 0x2B6B3F, dark: 0x7CC497, dl: 0x3F6B52, dd: 0x93C4A6, \.greenInk))
    static let orange = Tag(fill: Color(light: 0xFAEDE0, dark: 0x362818, dl: 0xF9E6DA, dd: 0x3A2A22, \.orangeFill),
                            ink: Color(light: 0x8C4A12, dark: 0xEBA867, dl: 0x9A4E2C, dd: 0xEBA886, \.orangeInk))
    static let red = Tag(fill: Color(light: 0xFCE8E6, dark: 0x3A1F1D, dl: 0xF7E1E1, dd: 0x3C2427, \.redFill),
                         ink: Color(light: 0xA8302A, dark: 0xF08A84, dl: 0xA23E47, dd: 0xEE9499, \.redInk))
    static let blue = Tag(fill: Color(light: 0xE5EFF9, dark: 0x1C2A3A, dl: 0xE2EDEE, dd: 0x1F2F31, \.blueFill),
                          ink: Color(light: 0x1F5E9E, dark: 0x7DB3EE, dl: 0x3D6A70, dd: 0x8DC0C4, \.blueInk))
    static let grey = Tag(fill: Color(light: 0xEFEFED, dark: 0x2A2A2A, dl: 0xF0E8E0, dd: 0x2C3430, \.greyFill),
                          ink: Color(light: 0x5F5E5A, dark: 0xA9A9A6, dl: 0x625C55, dd: 0xA9ADA6, \.greyInk))
    static let yellow = Tag(fill: Color(light: 0xFBF3D5, dark: 0x332C14, dl: 0xFBEFD8, dd: 0x352E1C, \.yellowFill),
                            ink: Color(light: 0x7A5D00, dark: 0xE3C65E, dl: 0x80611F, dd: 0xE6C77E, \.yellowInk))
    static let purple = Tag(fill: Color(light: 0xF0E9F8, dark: 0x2B2236, dl: 0xF2E5EC, dd: 0x33242D, \.purpleFill),
                            ink: Color(light: 0x6440A0, dark: 0xC3A4EE, dl: 0x7E4A66, dd: 0xD9A6C2, \.purpleInk))
    static let pink = Tag(fill: Color(light: 0xFBE8F1, dark: 0x382030, dl: 0xF8E6E8, dd: 0x3A2429, \.pinkFill),
                          ink: Color(light: 0x9C2E66, dark: 0xF09AC4, dl: 0x9A4A58, dd: 0xEBA3AE, \.pinkInk))
}

// MARK: - Generated themes

/// The few colours a generated theme is made from, per mode.
struct ThemeSeed {
    var page, side, ink, accent: UInt32
    var green, orange, red, blue, yellow, purple, pink, grey: UInt32

    static let seeds = baseSeeds.merging(extraSeeds) { a, _ in a }

    private static let baseSeeds: [Palette: (light: ThemeSeed, dark: ThemeSeed)] = [
        .ocean: (ThemeSeed(page: 0xF6FAFC, side: 0xE9F1F5, ink: 0x1F3440, accent: 0x1F7A99, green: 0x2E8B6E, orange: 0xD9822B, red: 0xD2505A,
                           blue: 0x2F74B5, yellow: 0xB8920F, purple: 0x6E5BB8, pink: 0xC2508A, grey: 0x8A9AA3),
                 ThemeSeed(page: 0x0F1A20, side: 0x14222A, ink: 0xDCE8EE, accent: 0x4FB3D4, green: 0x5CC39A, orange: 0xE89B55, red: 0xEC7A80,
                           blue: 0x6FA8E6, yellow: 0xE2C35A, purple: 0xA898E8, pink: 0xE58AB8, grey: 0x7E8F98)),
        .forest: (ThemeSeed(page: 0xF7F9F4, side: 0xECF1E6, ink: 0x26332A, accent: 0x3F7A4A, green: 0x4E8A55, orange: 0xC77A2E, red: 0xC0504A,
                            blue: 0x3F7391, yellow: 0xA88A1C, purple: 0x74609A, pink: 0xB45A7E, grey: 0x8E978A),
                  ThemeSeed(page: 0x141A15, side: 0x1A221B, ink: 0xE2E8DC, accent: 0x7DBF85, green: 0x8CCB8F, orange: 0xE2A262, red: 0xE57F76,
                            blue: 0x7FB2CF, yellow: 0xDCC56A, purple: 0xB4A2D8, pink: 0xE094B2, grey: 0x8A9486)),
        .sakura: (ThemeSeed(page: 0xFFF8F9, side: 0xFBECEF, ink: 0x3D2A30, accent: 0xC24D72, green: 0x4F8F6B, orange: 0xD7834A, red: 0xC9434E,
                            blue: 0x4E7DB5, yellow: 0xB08A1E, purple: 0x8C5AAE, pink: 0xD05A8E, grey: 0x9E8E92),
                  ThemeSeed(page: 0x1E1619, side: 0x261B1F, ink: 0xF1E2E6, accent: 0xEE8FAE, green: 0x82C7A0, orange: 0xEBA37A, red: 0xF0808A,
                            blue: 0x8FB4E6, yellow: 0xE3C36E, purple: 0xC7A2E8, pink: 0xF29BC1, grey: 0x948589)),
        .lavender: (ThemeSeed(page: 0xFAF8FE, side: 0xF0ECFA, ink: 0x2E2A3D, accent: 0x6B55C7, green: 0x4C8F6E, orange: 0xD07F3A, red: 0xCC4B5B,
                              blue: 0x4A72C2, yellow: 0xAA8A1E, purple: 0x7E55C2, pink: 0xBE5294, grey: 0x948FA3),
                    ThemeSeed(page: 0x18161F, side: 0x1F1C29, ink: 0xE6E2F2, accent: 0xA898F0, green: 0x80C6A2, orange: 0xE8A26A, red: 0xEE7F8D,
                              blue: 0x8AA9EE, yellow: 0xE0C46A, purple: 0xBE9EF2, pink: 0xEC96C6, grey: 0x8C879B)),
        .sandstone: (ThemeSeed(page: 0xFCF8F1, side: 0xF3EADC, ink: 0x3A3226, accent: 0xB0632E, green: 0x6A8A4A, orange: 0xC9772A, red: 0xB9483D,
                               blue: 0x4F7690, yellow: 0xA6861A, purple: 0x7E5E8E, pink: 0xB0567A, grey: 0x9C9282),
                     ThemeSeed(page: 0x1D1913, side: 0x252019, ink: 0xEEE5D6, accent: 0xE39A62, green: 0xA9C27F, orange: 0xE8A565, red: 0xE57F70,
                               blue: 0x89AFC6, yellow: 0xE0C26A, purple: 0xBDA0CB, pink: 0xE39AB5, grey: 0x958B7B)),
        .mint: (ThemeSeed(page: 0xF6FCFA, side: 0xE7F4F0, ink: 0x213832, accent: 0x1E9A80, green: 0x2E9A62, orange: 0xD68535, red: 0xCF4D57,
                          blue: 0x2F7DB0, yellow: 0xAD8E14, purple: 0x6E5DB5, pink: 0xC0548A, grey: 0x879A95),
                ThemeSeed(page: 0x0F1B18, side: 0x14241F, ink: 0xDBEEE8, accent: 0x52D1B2, green: 0x6CD39A, orange: 0xEBA060, red: 0xEE7C85,
                          blue: 0x72B2E2, yellow: 0xE0C760, purple: 0xA99CEC, pink: 0xE68FBC, grey: 0x7D918B)),
        .ember: (ThemeSeed(page: 0xFFF9F5, side: 0xFAECE3, ink: 0x3A2620, accent: 0xD2552E, green: 0x5E8E4E, orange: 0xE07B26, red: 0xC8392F,
                           blue: 0x3F72A8, yellow: 0xB88A10, purple: 0x8350A0, pink: 0xC24E7A, grey: 0xA08F86),
                 ThemeSeed(page: 0x1C1412, side: 0x241A17, ink: 0xF3E3DC, accent: 0xFF8A5C, green: 0x98C98A, orange: 0xF5A055, red: 0xF57A6C,
                           blue: 0x82AEE0, yellow: 0xEBC660, purple: 0xC7A0E0, pink: 0xF08FB2, grey: 0x998781)),
        .nord: (ThemeSeed(page: 0xECEFF4, side: 0xE2E7EF, ink: 0x2E3440, accent: 0x5E81AC, green: 0x5F8A4E, orange: 0xC96F45, red: 0xBF616A,
                          blue: 0x5E81AC, yellow: 0xB8953A, purple: 0x9467A0, pink: 0xB4708F, grey: 0x8C93A0),
                ThemeSeed(page: 0x2E3440, side: 0x292E39, ink: 0xE5E9F0, accent: 0x88C0D0, green: 0xA3BE8C, orange: 0xD08770, red: 0xBF616A,
                          blue: 0x81A1C1, yellow: 0xEBCB8B, purple: 0xB48EAD, pink: 0xC895B4, grey: 0x7B8394)),
        .solarized: (ThemeSeed(page: 0xFDF6E3, side: 0xEEE8D5, ink: 0x3E525A, accent: 0x268BD2, green: 0x859900, orange: 0xCB4B16, red: 0xDC322F,
                               blue: 0x268BD2, yellow: 0xB58900, purple: 0x6C71C4, pink: 0xD33682, grey: 0x93A1A1),
                     ThemeSeed(page: 0x002B36, side: 0x00242E, ink: 0xC5CFCF, accent: 0x2AA1E8, green: 0x9BB000, orange: 0xE0652C, red: 0xEC4F4B,
                               blue: 0x3A9FE0, yellow: 0xCFA200, purple: 0x8A8FE0, pink: 0xE45A9C, grey: 0x839496)),
    ]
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

    static func of(_ p: Palette, dark: Bool) -> ThemeTokens {
        let t = table[p] ?? table[.ocean]!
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
