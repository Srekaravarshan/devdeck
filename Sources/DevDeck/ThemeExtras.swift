import SwiftUI

// MARK: - More generated themes

private func seed(_ page: UInt32, _ side: UInt32, _ ink: UInt32, _ accent: UInt32,
                  _ green: UInt32, _ orange: UInt32, _ red: UInt32, _ blue: UInt32,
                  _ yellow: UInt32, _ purple: UInt32, _ pink: UInt32, _ grey: UInt32) -> ThemeSeed {
    ThemeSeed(page: page, side: side, ink: ink, accent: accent, green: green, orange: orange, red: red,
              blue: blue, yellow: yellow, purple: purple, pink: pink, grey: grey)
}

extension ThemeSeed {
    /// Arguments: page, side, ink, accent, then green, orange, red, blue, yellow, purple, pink, grey.
    static let extraSeeds: [Palette: (light: ThemeSeed, dark: ThemeSeed)] = [
        .midnight: (seed(0xF5F7FB, 0xE8ECF5, 0x1C2333, 0x3B5BDB, 0x2F8F62, 0xD27A2C, 0xCC4452, 0x3B6FD0, 0xB08C14, 0x6F55C9, 0xC2508E, 0x8A93A6),
                    seed(0x0B1020, 0x10172B, 0xDDE3F5, 0x7C9CFF, 0x63CE97, 0xEBA15C, 0xF07A86, 0x7BA7FF, 0xE6C65E, 0xB19BFF, 0xF08FC2, 0x7A839A)),
        .sunset: (seed(0xFFF7F0, 0xFCE6D6, 0x3B2422, 0xE0533D, 0x5A8F4E, 0xE58A2B, 0xC8333A, 0x3F74B0, 0xB98C12, 0x8A4FA6, 0xD04C82, 0xA08E88),
                  seed(0x1F1416, 0x2A1A1D, 0xF5E1DA, 0xFF7A59, 0x93CC84, 0xFFA552, 0xFF6B6B, 0x86AEE6, 0xF0C75A, 0xC89BE6, 0xFF8CB8, 0x9C8783)),
        .citrus: (seed(0xFCFDF2, 0xF1F5D8, 0x2F3318, 0x7FA31A, 0x4E9A2E, 0xE08A16, 0xCC4038, 0x3878A8, 0xC09A00, 0x7A58A8, 0xC2508A, 0x969A80),
                  seed(0x171A0E, 0x1E2212, 0xE8EED0, 0xC4E04A, 0x9BDB6A, 0xF5AE4A, 0xF27A6E, 0x7FB4DE, 0xF2D649, 0xBDA2E0, 0xEE95BE, 0x8E937A)),
        .ruby: (seed(0xFFF7F8, 0xF8E3E7, 0x3A1C24, 0xB3123A, 0x3F8A5E, 0xD07A30, 0xC0182F, 0x3C6FB0, 0xAC8616, 0x7E4CA8, 0xC23E82, 0xA08A90),
                seed(0x1C0F13, 0x26141A, 0xF3DDE3, 0xF0567A, 0x7FC79C, 0xEBA067, 0xFF5C6E, 0x86ABE6, 0xE6C468, 0xC59CE8, 0xF58DC0, 0x98828A)),
        .cobalt: (seed(0xF4F8FF, 0xE2ECFC, 0x15233F, 0x0F5BD8, 0x22905E, 0xD9802A, 0xD03A48, 0x0F5BD8, 0xB08A0C, 0x6A4FCC, 0xC2468E, 0x8592A8),
                  seed(0x0A1428, 0x0F1C36, 0xD8E4FA, 0x4D8DFF, 0x5BD39A, 0xF2A55A, 0xF77682, 0x6FA6FF, 0xF0CE5A, 0xA894FF, 0xF08BC6, 0x7887A0)),
        .sepia: (seed(0xF8F1E3, 0xEDE1C8, 0x3B2E1E, 0x8A5A2B, 0x5E7F3A, 0xB86A22, 0xA8402E, 0x4A6A84, 0x9C7C14, 0x765A82, 0xA0526E, 0x9A8C74),
                 seed(0x1E1912, 0x272017, 0xE9DDC6, 0xD19A5E, 0xA7BE7E, 0xE0A160, 0xE07E68, 0x8EAEC4, 0xDBBF68, 0xB8A0C2, 0xD999B0, 0x938874)),
        .mono: (seed(0xFFFFFF, 0xF2F2F2, 0x111111, 0x333333, 0x3E7D52, 0xB8742E, 0xB8403F, 0x41689A, 0x9A8220, 0x6E5C96, 0xA05478, 0x8C8C8C),
                seed(0x121212, 0x1A1A1A, 0xEDEDED, 0xE0E0E0, 0x86C29A, 0xDDA46C, 0xE5827F, 0x8FAFD8, 0xD8C26E, 0xB3A4D8, 0xD898B6, 0x8A8A8A)),
        .neon: (seed(0xF7F5FF, 0xECE8FF, 0x1E1636, 0xE5199B, 0x12A66A, 0xF07A10, 0xE8203C, 0x2A6CF0, 0xC79A00, 0x8A2BE2, 0xE5199B, 0x9089A8),
                seed(0x0D0A1A, 0x140F26, 0xEDE6FF, 0xFF2EC4, 0x2EF5A0, 0xFF9A2E, 0xFF3D5C, 0x3DA5FF, 0xFFE43D, 0xB86BFF, 0xFF4FD2, 0x857C9E)),
        .aqua: (seed(0xF2FBFD, 0xDDF3F8, 0x15343C, 0x0BA5C7, 0x1E9A6A, 0xDB8530, 0xD24452, 0x1F78C2, 0xB0900E, 0x6C5CC2, 0xC24C8E, 0x84A0A6),
                seed(0x08191D, 0x0C2329, 0xD4F0F6, 0x3FD6F2, 0x58DBA4, 0xF0A85E, 0xF57A86, 0x6AB6F5, 0xEED260, 0xA89EF0, 0xEE8EC4, 0x76969C)),
        .slate: (seed(0xF7F8FA, 0xECEEF2, 0x25292F, 0x475569, 0x3F8A60, 0xC9782E, 0xC4474F, 0x3F6EA8, 0xA88A1E, 0x6E5CA8, 0xB0527E, 0x8E949C),
                 seed(0x15171B, 0x1C1F24, 0xE2E5EA, 0x94A3B8, 0x7EC49C, 0xE3A066, 0xEB7E84, 0x86A8DA, 0xDEC36A, 0xB0A2DE, 0xE094BA, 0x858B94)),
        .olive: (seed(0xF8F8F0, 0xECEDDC, 0x2E301F, 0x6B7A2A, 0x55862E, 0xC27A28, 0xB8463A, 0x45708C, 0xA48A14, 0x725E92, 0xA8567A, 0x94967E),
                 seed(0x181A11, 0x202317, 0xE5E8D2, 0xB5C46A, 0x9CC77A, 0xE2A662, 0xE48074, 0x8AB0C8, 0xDCC566, 0xB7A4D2, 0xDC9AB6, 0x8E9078)),
        .peach: (seed(0xFFF8F3, 0xFFE9DB, 0x3D2A22, 0xE2875A, 0x5A9060, 0xE38532, 0xD04848, 0x4878B0, 0xB89018, 0x8A5AAE, 0xD05A8E, 0xA8948A),
                 seed(0x1F1714, 0x2A1F1A, 0xF5E4DA, 0xFFAD85, 0x96CC8E, 0xFFAE66, 0xFF7E7A, 0x8AB2E8, 0xF0CD6A, 0xC8A2EA, 0xFF96C2, 0x9C8B84)),
        .aurora: (seed(0xF3FBF8, 0xE2F2F2, 0x1A2E33, 0x14A38B, 0x23A06A, 0xD88634, 0xD04858, 0x2E78BE, 0xB0920E, 0x7A5CC8, 0xC64E96, 0x86A09C),
                  seed(0x0B141C, 0x0F1D26, 0xD8EEF0, 0x5EE6B8, 0x6BE39A, 0xF2AA60, 0xF5788A, 0x70B4F5, 0xEED660, 0xB49CF5, 0xF08CCB, 0x7891A0)),
        .coffee: (seed(0xFAF6F2, 0xEFE6DD, 0x33261D, 0x7B4B2A, 0x5A8248, 0xBF7430, 0xB4443A, 0x4A6E8C, 0xA0841A, 0x76588C, 0xA8527A, 0x9C8E82),
                  seed(0x1A1411, 0x231B16, 0xEBDDD2, 0xC98E5F, 0x9FC086, 0xE0A266, 0xE27E6E, 0x8AACC8, 0xDCC06A, 0xB8A0CC, 0xDC98B6, 0x958880)),
        .graffiti: (seed(0xF1EFEA, 0xE4E1DA, 0x1E1E1E, 0xE0177A, 0x1F9E3F, 0xE86A00, 0xD81E2A, 0x1E6FE8, 0xC79A00, 0x7A22D0, 0xE0177A, 0x8C8C8C),
                    seed(0x17171A, 0x1F1F23, 0xF2F2F2, 0xFF3D9A, 0x5CF07A, 0xFF9A2E, 0xFF4D5A, 0x4DA3FF, 0xFFE14D, 0xB57CFF, 0xFF5CB0, 0x8E8E95)),
        .blueprint: (seed(0xEEF4FB, 0xE0EAF6, 0x0F2A4A, 0x1E5FB4, 0x2A8A5E, 0xD07A2A, 0xC8414E, 0x1E5FB4, 0xA88A14, 0x5E52B8, 0xB24C86, 0x7F93AA),
                     seed(0x0E2A4F, 0x0B2343, 0xE3EEFB, 0x8CC4FF, 0x7FDCAE, 0xFFB46E, 0xFF8A94, 0x9CCBFF, 0xFFE07A, 0xC2B2FF, 0xFFA2D2, 0x8FA6C2)),
        .terminal: (seed(0xF3F8F1, 0xE6EFE3, 0x15301A, 0x1F8A3A, 0x1F8A3A, 0xC27A12, 0xC23A32, 0x2A6E9E, 0x9E8A0A, 0x6A5AA0, 0xA84E80, 0x7E907E),
                    seed(0x0A0F0A, 0x0E140E, 0xB8F5C0, 0x39FF6A, 0x39FF6A, 0xFFB43D, 0xFF5F56, 0x5FC8FF, 0xF5E94A, 0xC69CFF, 0xFF7AC6, 0x6E8A72)),
        .confetti: (seed(0xFFFDF8, 0xFAF3E6, 0x2F2A3A, 0x7A4DFF, 0x2FA36A, 0xF08A24, 0xE5484D, 0x2E7DE0, 0xD6A400, 0x7A4DFF, 0xE8559A, 0x9A94A0),
                    seed(0x16131E, 0x1D1927, 0xECE6F7, 0xA98BFF, 0x6EE0A4, 0xFFAE5C, 0xFF7378, 0x6FB0FF, 0xFFD95C, 0xB59CFF, 0xFF8CC2, 0x8C8698)),
        .galaxy: (seed(0xF6F5FC, 0xEAE8F7, 0x221E3A, 0x5B47D6, 0x2E9A72, 0xD9822E, 0xD2465A, 0x3A6CD8, 0xB0900E, 0x5B47D6, 0xC64C9C, 0x8E8AA8),
                  seed(0x0B0A1A, 0x110F24, 0xE3E0F7, 0x9D8CFF, 0x6EDDB0, 0xF5AE66, 0xFF7A8E, 0x7EA8FF, 0xF2D66A, 0xB8A8FF, 0xF59AD8, 0x7E7A98)),
    ]
}

// MARK: - Patterned themes

/// A pattern drawn faintly over the main window for a few themes. It never takes clicks.
enum Decor: String { case graffiti, blueprint, terminal, confetti, galaxy }

extension Palette {
    var decor: Decor? { Decor(rawValue: rawValue) }
}

/// Small seeded random generator, so a pattern looks the same on every redraw.
struct SeededRandom {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    /// Uniform in 0..<1.
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func range(_ lo: Double, _ hi: Double) -> Double { lo + (hi - lo) * unit() }
    mutating func pick<T>(_ xs: [T]) -> T { xs[Int(next() % UInt64(xs.count))] }
}

struct DecorLayer: View {
    let decor: Decor
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        Canvas(rendersAsynchronously: true) { ctx, size in
            switch decor {
            case .graffiti: Self.graffiti(&ctx, size, dark)
            case .blueprint: Self.blueprint(&ctx, size, dark)
            case .terminal: Self.scanlines(&ctx, size, dark)
            case .confetti: Self.confetti(&ctx, size, dark)
            case .galaxy: Self.stars(&ctx, size, dark)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private static func hues(_ dark: Bool) -> [Color] {
        let s = ThemeSeed.seeds[.graffiti]!
        let x = dark ? s.dark : s.light
        return [x.pink, x.green, x.blue, x.yellow, x.orange, x.purple].map(Self.color)
    }

    static func color(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// Spray-paint clouds with drips, scribbled tags, outlined stars and splatter, in tile-sized cells.
    private static func graffiti(_ ctx: inout GraphicsContext, _ size: CGSize, _ dark: Bool) {
        let colors = hues(dark)
        let a = dark ? 0.13 : 0.10
        let cell: CGFloat = 340
        let cols = Int(ceil(size.width / cell)), rows = Int(ceil(size.height / cell))
        for r in 0..<max(rows, 1) {
            for c in 0..<max(cols, 1) {
                var rng = SeededRandom(UInt64(r * 977 + c * 131 + 7))
                let ox = CGFloat(c) * cell, oy = CGFloat(r) * cell
                // Spray cloud: a soft radial blob.
                let col = rng.pick(colors)
                let cx = ox + rng.range(40, cell - 40), cy = oy + rng.range(40, cell - 80)
                let rad = rng.range(46, 90)
                let blob = Path(ellipseIn: CGRect(x: cx - rad, y: cy - rad, width: rad * 2, height: rad * 2))
                ctx.fill(blob, with: .radialGradient(Gradient(colors: [col.opacity(a * 1.6), col.opacity(0)]),
                                                     center: CGPoint(x: cx, y: cy), startRadius: 0, endRadius: rad))
                // Drips running down from the cloud.
                for _ in 0..<Int(rng.range(2, 5)) {
                    let dx = cx + rng.range(-rad * 0.6, rad * 0.6), top = cy + rng.range(rad * 0.2, rad * 0.5)
                    let len = rng.range(30, 110), w = rng.range(2.5, 5)
                    var drip = Path()
                    drip.move(to: CGPoint(x: dx, y: top)); drip.addLine(to: CGPoint(x: dx, y: top + len))
                    ctx.stroke(drip, with: .color(col.opacity(a * 1.4)), style: StrokeStyle(lineWidth: w, lineCap: .round))
                    ctx.fill(Path(ellipseIn: CGRect(x: dx - w, y: top + len - w, width: w * 2, height: w * 2.4)), with: .color(col.opacity(a * 1.4)))
                }
                // Scribbled tag: a looping squiggle.
                let tag = rng.pick(colors)
                var p = Path()
                var x = ox + rng.range(20, cell * 0.4), y = oy + rng.range(cell * 0.55, cell - 40)
                p.move(to: CGPoint(x: x, y: y))
                for _ in 0..<Int(rng.range(5, 9)) {
                    let nx = x + rng.range(18, 40), ny = y + rng.range(-26, 26)
                    p.addCurve(to: CGPoint(x: nx, y: ny),
                               control1: CGPoint(x: x + rng.range(-10, 40), y: y - rng.range(20, 50)),
                               control2: CGPoint(x: nx - rng.range(-10, 40), y: ny + rng.range(20, 50)))
                    x = nx; y = ny
                }
                ctx.stroke(p, with: .color(tag.opacity(a * 1.8)), style: StrokeStyle(lineWidth: rng.range(3, 6), lineCap: .round, lineJoin: .round))
                // Outlined star.
                if rng.unit() < 0.6 {
                    let sc = CGPoint(x: ox + rng.range(30, cell - 30), y: oy + rng.range(30, cell - 30)), sr = rng.range(12, 24)
                    var star = Path()
                    for i in 0..<10 {
                        let ang = Double(i) * .pi / 5 - .pi / 2, rr = i % 2 == 0 ? sr : sr * 0.45
                        let pt = CGPoint(x: sc.x + rr * cos(ang), y: sc.y + rr * sin(ang))
                        i == 0 ? star.move(to: pt) : star.addLine(to: pt)
                    }
                    star.closeSubpath()
                    ctx.stroke(star, with: .color(rng.pick(colors).opacity(a * 2)), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
                }
                // Splatter.
                for _ in 0..<Int(rng.range(8, 18)) {
                    let d = rng.range(1.5, 5)
                    ctx.fill(Path(ellipseIn: CGRect(x: cx + rng.range(-rad * 1.6, rad * 1.6), y: cy + rng.range(-rad * 1.6, rad * 1.6), width: d, height: d)),
                             with: .color(col.opacity(a * 1.6)))
                }
            }
        }
    }

    /// Engineering grid: fine lines every 16 pt, heavier every 80 pt.
    private static func blueprint(_ ctx: inout GraphicsContext, _ size: CGSize, _ dark: Bool) {
        let line = dark ? Color.white : color(0x1E5FB4)
        var fine = Path(), bold = Path()
        var x: CGFloat = 0
        while x <= size.width {
            let r = CGRect(x: x, y: 0, width: 0.5, height: size.height)
            if Int(x) % 80 == 0 { bold.addRect(r) } else { fine.addRect(r) }
            x += 16
        }
        var y: CGFloat = 0
        while y <= size.height {
            let r = CGRect(x: 0, y: y, width: size.width, height: 0.5)
            if Int(y) % 80 == 0 { bold.addRect(r) } else { fine.addRect(r) }
            y += 16
        }
        ctx.fill(fine, with: .color(line.opacity(dark ? 0.05 : 0.06)))
        ctx.fill(bold, with: .color(line.opacity(dark ? 0.12 : 0.14)))
    }

    /// CRT scanlines plus a faint glow at the top.
    private static func scanlines(_ ctx: inout GraphicsContext, _ size: CGSize, _ dark: Bool) {
        var lines = Path()
        var y: CGFloat = 0
        while y <= size.height { lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 1)); y += 3 }
        ctx.fill(lines, with: .color((dark ? Color.black : color(0x15301A)).opacity(dark ? 0.22 : 0.035)))
        let glow = color(dark ? 0x39FF6A : 0x1F8A3A)
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(colors: [glow.opacity(dark ? 0.05 : 0.03), .clear]),
                                       startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 0.4)))
    }

    /// Scattered paper confetti: small rotated rectangles and dots.
    private static func confetti(_ ctx: inout GraphicsContext, _ size: CGSize, _ dark: Bool) {
        let s = ThemeSeed.seeds[.confetti]!
        let x = dark ? s.dark : s.light
        let colors = [x.accent, x.pink, x.yellow, x.green, x.blue, x.orange].map(color)
        var rng = SeededRandom(42)
        let n = Int(size.width * size.height / 9000)
        for _ in 0..<n {
            let c = rng.pick(colors).opacity(dark ? 0.20 : 0.18)
            let pt = CGPoint(x: rng.range(0, size.width), y: rng.range(0, size.height))
            if rng.unit() < 0.35 {
                let d = rng.range(3, 6)
                ctx.fill(Path(ellipseIn: CGRect(x: pt.x, y: pt.y, width: d, height: d)), with: .color(c))
            } else {
                var g = ctx
                g.translateBy(x: pt.x, y: pt.y)
                g.rotate(by: .degrees(rng.range(0, 180)))
                g.fill(Path(roundedRect: CGRect(x: -5, y: -2, width: rng.range(7, 12), height: 4), cornerRadius: 1), with: .color(c))
            }
        }
    }

    /// Stars of a few sizes, with an occasional sparkle.
    private static func stars(_ ctx: inout GraphicsContext, _ size: CGSize, _ dark: Bool) {
        let ink = dark ? Color.white : color(0x5B47D6)
        var rng = SeededRandom(7)
        let n = Int(size.width * size.height / 5000)
        for _ in 0..<n {
            let pt = CGPoint(x: rng.range(0, size.width), y: rng.range(0, size.height))
            let d = rng.range(0.8, 2.4)
            ctx.fill(Path(ellipseIn: CGRect(x: pt.x, y: pt.y, width: d, height: d)),
                     with: .color(ink.opacity(rng.range(dark ? 0.15 : 0.08, dark ? 0.45 : 0.2))))
            if rng.unit() < 0.04 {
                var spark = Path(), l = rng.range(5, 9)
                spark.move(to: CGPoint(x: pt.x - l, y: pt.y)); spark.addLine(to: CGPoint(x: pt.x + l, y: pt.y))
                spark.move(to: CGPoint(x: pt.x, y: pt.y - l)); spark.addLine(to: CGPoint(x: pt.x, y: pt.y + l))
                ctx.stroke(spark, with: .color(ink.opacity(dark ? 0.35 : 0.15)), lineWidth: 0.8)
            }
        }
    }
}
