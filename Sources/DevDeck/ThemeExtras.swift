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
        // Washi paper, sumi ink, hinomaru red; seigaiha waves and a rising sun.
        .japan: (seed(0xF7F3EA, 0xEDE5D6, 0x2B2620, 0xC8102E, 0x3F7F4E, 0xD07A2A, 0xC8102E, 0x2F5D8C, 0xB08A1A, 0x6E4E8E, 0xC24A7A, 0x958B7E),
                 seed(0x141212, 0x1C1918, 0xEDE6DA, 0xFF4A5A, 0x7FC08C, 0xEBA160, 0xFF5A66, 0x7FA8D8, 0xE6C46A, 0xB49AD2, 0xF08EB4, 0x8E8680)),
        // Neon night city: magenta and cyan over a skyline.
        .tokyo: (seed(0xF5F3FA, 0xE9E5F4, 0x1B1630, 0xD6197F, 0x14A374, 0xEB7A14, 0xE0263E, 0x0E8FB8, 0xB89400, 0x7A3CD6, 0xD6197F, 0x8C88A0),
                 seed(0x0E0B1A, 0x151027, 0xEDE6FF, 0xFF2E88, 0x2EF0A8, 0xFFA03A, 0xFF4D6A, 0x22D3EE, 0xFFE04A, 0xB77CFF, 0xFF4FB0, 0x837C9C)),
        // Cream stone, navy and red; the tower and café awning stripes.
        .paris: (seed(0xF8F4EE, 0xEDE5DA, 0x2A2530, 0x1F3A93, 0x4F8A5E, 0xD0802E, 0xC8102E, 0x1F3A93, 0xB08E22, 0x7A4E9A, 0xC24E86, 0x9A9088),
                 seed(0x15141C, 0x1C1A25, 0xECE6EE, 0x8AA4FF, 0x86C99A, 0xEDA766, 0xFF6070, 0x8AA4FF, 0xE8CC6E, 0xC0A2E6, 0xF29AC2, 0x8E8894)),
        // Pastel pink and sky blue; speed lines, halftone, sparkles and petals.
        .anime: (seed(0xFFF7FB, 0xFDE8F3, 0x33223A, 0xE8458F, 0x2FA46E, 0xF08A30, 0xE53E5A, 0x3A8EE6, 0xD4A100, 0x8A52D6, 0xE8458F, 0xA08FA6),
                 seed(0x1A1220, 0x23182B, 0xF6E6F2, 0xFF7AB8, 0x6EE0A8, 0xFFB066, 0xFF7088, 0x7AB8FF, 0xFFDC66, 0xC49CFF, 0xFF8CC4, 0x938699)),
        // Gold and amber with lightning and scale-triangle (uroko) pattern.
        .thunder: (seed(0xFFFBEA, 0xFBF0CC, 0x2A2410, 0xC98A00, 0x4E8A2E, 0xE07A10, 0xC8392A, 0x2F6EB0, 0xC98A00, 0x7A54A0, 0xC04E7E, 0x9C9478),
                   seed(0x16130A, 0x1F1A0D, 0xF5EDCC, 0xFFC93C, 0x9AD27A, 0xFFA64A, 0xFF6A5A, 0x7AB0F0, 0xFFD84A, 0xC4A2E6, 0xF29AC0, 0x948C70)),
        // Green and black checkerboard (ichimatsu) with hemp-leaf stars.
        .kimono: (seed(0xF4F6F2, 0xE5EBE4, 0x1E2420, 0x1F7A5A, 0x1F7A5A, 0xC9782A, 0xC23E3E, 0x2F6A94, 0xA88A1A, 0x6A54A0, 0xB44E80, 0x8A948C),
                  seed(0x0F1311, 0x151B18, 0xE2EAE5, 0x3FBF8A, 0x3FBF8A, 0xE8A462, 0xF07070, 0x7AAED8, 0xE2C866, 0xB4A0E0, 0xE896BC, 0x7E8A84)),
        // Race red and asphalt; checkered flags, speed streaks and tyre tracks.
        .racing: (seed(0xF6F6F6, 0xE9E9EA, 0x1A1A1A, 0xD7262E, 0x2E9A4E, 0xF07A10, 0xD7262E, 0x2A6ED8, 0xD4A600, 0x7A4ACC, 0xD0407E, 0x8E8E92),
                  seed(0x121214, 0x1A1A1D, 0xEEEEEE, 0xFF3B3B, 0x5CDB7E, 0xFFA03A, 0xFF4A4A, 0x5AA0FF, 0xFFD43A, 0xB08CFF, 0xFF7AB4, 0x86868C)),
    ]
}

// MARK: - Patterned themes

/// A pattern drawn faintly over the main window for a few themes. It never takes clicks.
enum Decor: String { case graffiti, blueprint, terminal, confetti, galaxy, japan, tokyo, paris, anime, thunder, kimono, racing }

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
            case .japan: Self.japan(&ctx, size, dark)
            case .tokyo: Self.tokyo(&ctx, size, dark)
            case .paris: Self.paris(&ctx, size, dark)
            case .anime: Self.anime(&ctx, size, dark)
            case .thunder: Self.thunder(&ctx, size, dark)
            case .kimono: Self.kimono(&ctx, size, dark)
            case .racing: Self.racing(&ctx, size, dark)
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

    private static func tone(_ p: Palette, _ dark: Bool) -> ThemeSeed {
        let x = ThemeSeed.seeds[p]!
        return dark ? x.dark : x.light
    }

    /// Seigaiha: rows of overlapping concentric arcs, plus a faint rising sun top right.
    private static func japan(_ ctx: inout GraphicsContext, _ size: CGSize, _ dark: Bool) {
        let t = tone(.japan, dark)
        let sun = color(t.accent)
        let r = min(size.width, size.height) * 0.22
        ctx.fill(Path(ellipseIn: CGRect(x: size.width - r * 1.4, y: r * 0.25, width: r * 2, height: r * 2)), with: .color(sun.opacity(dark ? 0.09 : 0.07)))
        let wave = color(dark ? 0x7FA8D8 : 0x2F5D8C).opacity(dark ? 0.08 : 0.07)
        let R: CGFloat = 26
        var row = 0
        var y = size.height * 0.55
        while y < size.height + R {
            var x: CGFloat = row % 2 == 0 ? 0 : R
            while x < size.width + R {
                for k in 1...3 {
                    let rr = R * CGFloat(k) / 3
                    var arc = Path()
                    arc.addArc(center: CGPoint(x: x, y: y), radius: rr, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                    ctx.stroke(arc, with: .color(wave), lineWidth: 1)
                }
                x += R * 2
            }
            y += R * 0.5; row += 1
        }
    }

    /// Night skyline along the bottom with lit windows, and neon glow lines.
    private static func tokyo(_ ctx: inout GraphicsContext, _ size: CGSize, _ dark: Bool) {
        let t = tone(.tokyo, dark)
        let body = color(dark ? 0x000000 : t.ink).opacity(dark ? 0.35 : 0.05)
        let lit = [color(t.accent), color(t.blue), color(t.yellow)]
        var rng = SeededRandom(99)
        var x: CGFloat = 0
        let base = size.height
        while x < size.width {
            let w = rng.range(40, 90), h = rng.range(80, min(320, size.height * 0.45))
            let rect = CGRect(x: x, y: base - h, width: w, height: h)
            ctx.fill(Path(rect), with: .color(body))
            var wy = rect.minY + 10
            while wy < base - 8 {
                var wx = rect.minX + 6
                while wx < rect.maxX - 8 {
                    if rng.unit() < 0.22 {
                        ctx.fill(Path(CGRect(x: wx, y: wy, width: 4, height: 6)), with: .color(rng.pick(lit).opacity(dark ? 0.35 : 0.14)))
                    }
                    wx += 10
                }
                wy += 14
            }
            x += w + rng.range(2, 10)
        }
        for (i, c) in [color(t.accent), color(t.blue)].enumerated() {
            let y = size.height * (0.18 + 0.1 * CGFloat(i))
            ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1.5)), with: .color(c.opacity(dark ? 0.16 : 0.08)))
        }
    }

    /// Café-awning stripes along the top and the tower's outline bottom right.
    private static func paris(_ ctx: inout GraphicsContext, _ size: CGSize, _ dark: Bool) {
        let t = tone(.paris, dark)
        let navy = color(t.accent).opacity(dark ? 0.10 : 0.07), red = color(t.red).opacity(dark ? 0.10 : 0.07)
        var x: CGFloat = 0, i = 0
        while x < size.width {
            ctx.fill(Path(CGRect(x: x, y: 0, width: 22, height: 14)), with: .color(i % 2 == 0 ? navy : red))
            x += 22; i += 1
        }
        // Tower: two legs curving into a spire, an arch, and cross beams.
        let h = min(size.height * 0.6, 420), w = h * 0.42
        let bx = size.width - w - 40, by = size.height - 10
        let ink = color(dark ? 0xECE6EE : t.ink).opacity(dark ? 0.10 : 0.08)
        var p = Path()
        p.move(to: CGPoint(x: bx, y: by))
        p.addQuadCurve(to: CGPoint(x: bx + w / 2, y: by - h), control: CGPoint(x: bx + w * 0.38, y: by - h * 0.35))
        p.addQuadCurve(to: CGPoint(x: bx + w, y: by), control: CGPoint(x: bx + w * 0.62, y: by - h * 0.35))
        var arch = Path()
        arch.addArc(center: CGPoint(x: bx + w / 2, y: by), radius: w * 0.26, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        ctx.stroke(p, with: .color(ink), lineWidth: 2)
        ctx.stroke(arch, with: .color(ink), lineWidth: 2)
        for f in [0.3, 0.55, 0.75] as [CGFloat] {
            let y = by - h * f, half = w * 0.5 * pow(1 - f, 1.6) + 4
            ctx.fill(Path(CGRect(x: bx + w / 2 - half, y: y, width: half * 2, height: 2)), with: .color(ink))
        }
    }

    /// Speed lines from the top-right corner, a halftone patch, sparkles and drifting petals.
    private static func anime(_ ctx: inout GraphicsContext, _ size: CGSize, _ dark: Bool) {
        let t = tone(.anime, dark)
        let pink = color(t.accent), sky = color(t.blue)
        var rng = SeededRandom(11)
        let corner = CGPoint(x: size.width, y: 0)
        for _ in 0..<26 {
            let ang = rng.range(.pi * 0.52, .pi * 0.98), len = rng.range(160, 420)
            var l = Path()
            l.move(to: corner)
            l.addLine(to: CGPoint(x: corner.x + cos(ang) * len, y: corner.y + sin(ang) * len))
            ctx.stroke(l, with: .color(sky.opacity(dark ? 0.08 : 0.07)), lineWidth: rng.range(0.8, 2.2))
        }
        var y: CGFloat = size.height - 160
        while y < size.height {
            var x: CGFloat = 0
            while x < 220 {
                let d = 5 * (1 - x / 220) * ((y - (size.height - 160)) / 160)
                if d > 0.4 { ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)), with: .color(pink.opacity(dark ? 0.16 : 0.12))) }
                x += 9
            }
            y += 9
        }
        for _ in 0..<Int(size.width * size.height / 30000) {
            let pt = CGPoint(x: rng.range(0, size.width), y: rng.range(0, size.height))
            if rng.unit() < 0.5 {
                var petal = ctx
                petal.translateBy(x: pt.x, y: pt.y); petal.rotate(by: .degrees(rng.range(0, 360)))
                petal.fill(Path(ellipseIn: CGRect(x: -6, y: -3, width: 12, height: 6)), with: .color(pink.opacity(dark ? 0.16 : 0.13)))
            } else {
                var s = Path(); let l = rng.range(4, 8)
                s.move(to: CGPoint(x: pt.x - l, y: pt.y)); s.addLine(to: CGPoint(x: pt.x + l, y: pt.y))
                s.move(to: CGPoint(x: pt.x, y: pt.y - l)); s.addLine(to: CGPoint(x: pt.x, y: pt.y + l))
                ctx.stroke(s, with: .color(sky.opacity(dark ? 0.22 : 0.16)), lineWidth: 1.2)
            }
        }
    }

    /// Uroko: alternating rows of triangles, with a few lightning bolts.
    private static func thunder(_ ctx: inout GraphicsContext, _ size: CGSize, _ dark: Bool) {
        let t = tone(.thunder, dark)
        let tri = color(t.accent).opacity(dark ? 0.07 : 0.09)
        let w: CGFloat = 36, h: CGFloat = 30
        var row = 0
        var y: CGFloat = 0
        while y < size.height {
            var x: CGFloat = row % 2 == 0 ? 0 : -w / 2
            while x < size.width {
                var p = Path()
                p.move(to: CGPoint(x: x, y: y + h)); p.addLine(to: CGPoint(x: x + w / 2, y: y)); p.addLine(to: CGPoint(x: x + w, y: y + h)); p.closeSubpath()
                ctx.fill(p, with: .color(tri))
                x += w
            }
            y += h; row += 1
        }
        var rng = SeededRandom(3)
        let bolt = color(dark ? 0xFFE14D : 0xE07A10).opacity(dark ? 0.22 : 0.18)
        for _ in 0..<max(2, Int(size.width / 400)) {
            var x = rng.range(40, size.width - 40), y = rng.range(20, size.height * 0.5)
            var p = Path(); p.move(to: CGPoint(x: x, y: y))
            for i in 0..<5 {
                x += i % 2 == 0 ? rng.range(-26, -10) : rng.range(14, 30); y += rng.range(24, 44)
                p.addLine(to: CGPoint(x: x, y: y))
            }
            ctx.stroke(p, with: .color(bolt), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .miter))
        }
    }

    /// Ichimatsu checkerboard with a few hemp-leaf (asanoha) stars.
    private static func kimono(_ ctx: inout GraphicsContext, _ size: CGSize, _ dark: Bool) {
        let t = tone(.kimono, dark)
        let sq = color(dark ? 0x000000 : t.accent).opacity(dark ? 0.22 : 0.06)
        let c: CGFloat = 28
        var squares = Path()
        var r = 0
        var y: CGFloat = 0
        while y < size.height {
            var x: CGFloat = r % 2 == 0 ? 0 : c
            while x < size.width { squares.addRect(CGRect(x: x, y: y, width: c, height: c)); x += c * 2 }
            y += c; r += 1
        }
        ctx.fill(squares, with: .color(sq))
        var rng = SeededRandom(21)
        let leaf = color(t.accent).opacity(dark ? 0.20 : 0.14)
        for _ in 0..<max(3, Int(size.width * size.height / 120_000)) {
            let cx = rng.range(30, size.width - 30), cy = rng.range(30, size.height - 30), rr = rng.range(14, 22)
            var p = Path()
            for i in 0..<6 {
                let a = Double(i) * .pi / 3
                p.move(to: CGPoint(x: cx, y: cy)); p.addLine(to: CGPoint(x: cx + rr * cos(a), y: cy + rr * sin(a)))
            }
            ctx.stroke(p, with: .color(leaf), lineWidth: 1.4)
        }
    }

    /// Checkered band along the bottom, speed streaks and a dashed tyre track.
    private static func racing(_ ctx: inout GraphicsContext, _ size: CGSize, _ dark: Bool) {
        let t = tone(.racing, dark)
        let checker = color(dark ? 0xFFFFFF : 0x000000).opacity(dark ? 0.06 : 0.06)
        let c: CGFloat = 14
        for row in 0..<2 {
            var x: CGFloat = row % 2 == 0 ? 0 : c
            while x < size.width {
                ctx.fill(Path(CGRect(x: x, y: size.height - c * CGFloat(2 - row), width: c, height: c)), with: .color(checker))
                x += c * 2
            }
        }
        var rng = SeededRandom(8)
        let red = color(t.accent)
        for _ in 0..<14 {
            let y = rng.range(40, size.height - 60), x = rng.range(-40, size.width * 0.7), len = rng.range(120, 360)
            ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: len, height: rng.range(1.5, 3.5)), cornerRadius: 2),
                     with: .linearGradient(Gradient(colors: [red.opacity(0), red.opacity(dark ? 0.16 : 0.12)]),
                                           startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x + len, y: y)))
        }
        var track = Path()
        track.move(to: CGPoint(x: -20, y: size.height * 0.8))
        track.addCurve(to: CGPoint(x: size.width + 20, y: size.height * 0.35),
                       control1: CGPoint(x: size.width * 0.35, y: size.height * 0.95), control2: CGPoint(x: size.width * 0.6, y: size.height * 0.2))
        ctx.stroke(track, with: .color(color(t.ink).opacity(dark ? 0.08 : 0.06)), style: StrokeStyle(lineWidth: 8, dash: [6, 6]))
    }
}
