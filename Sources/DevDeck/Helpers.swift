import AppKit
import SwiftUI

// MARK: - Helpers area: small front-end tools that would otherwise be a web page away

enum HelperNav {
    static let prefix = "helpers:"
    static let colour = "helpers:colour"
    static let setup = "helpers:setup"
    static let log = "helpers:log"
    static let taskPrefix = "helpers:task:"
    static func task(_ id: String) -> String { taskPrefix + id }

    /// Pages in list order: (id, title, SF Symbol).
    static let pages: [(id: String, title: String, icon: String)] = [
        (setup, "Setup & connections", "powerplug"),
        (colour, "Colour", "eyedropper.halffull"),
    ]

    static func owns(_ id: String) -> Bool { id.hasPrefix(prefix) }
}

struct HelperPage: View {
    let id: String

    var body: some View {
        switch id {
        case HelperNav.colour: ColourHelperView().navigationTitle("Colour")
        case HelperNav.setup: SetupPageView()
        case HelperNav.log: DailyLogView().navigationTitle("Daily log")
        case _ where id.hasPrefix(HelperNav.taskPrefix): TaskPageView(id: String(id.dropFirst(HelperNav.taskPrefix.count)))
        default: EmptyStateView(systemImage: "questionmark.square.dashed", title: "Unknown helper", message: id)
        }
    }
}

// MARK: - Colour model

/// An sRGB colour with alpha, 0…1 per channel, and every text format the colour tool shows or reads.
struct RGBA: Equatable {
    var r: Double, g: Double, b: Double, a: Double = 1

    init(r: Double, g: Double, b: Double, a: Double = 1) {
        func c(_ v: Double) -> Double { min(max(v, 0), 1) }
        self.r = c(r); self.g = c(g); self.b = c(b); self.a = c(a)
    }

    init(hex: UInt32) {
        self.init(r: Double((hex >> 16) & 0xFF) / 255, g: Double((hex >> 8) & 0xFF) / 255, b: Double(hex & 0xFF) / 255)
    }

    init?(_ ns: NSColor) {
        guard let c = ns.usingColorSpace(.sRGB) else { return nil }
        self.init(r: c.redComponent, g: c.greenComponent, b: c.blueComponent, a: c.alphaComponent)
    }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }

    private func byte(_ v: Double) -> Int { Int((v * 255).rounded()) }
    var r8: Int { byte(r) }
    var g8: Int { byte(g) }
    var b8: Int { byte(b) }
    var rgb24: UInt32 { UInt32(r8) << 16 | UInt32(g8) << 8 | UInt32(b8) }

    var hex: String { String(format: "#%02X%02X%02X", r8, g8, b8) }
    var hexAlpha: String { hex + String(format: "%02X", byte(a)) }
    var rgbString: String { "rgb(\(r8), \(g8), \(b8))" }
    var rgbaString: String { "rgba(\(r8), \(g8), \(b8), \(Self.num(a, 2)))" }

    /// Hue 0…360, saturation and lightness 0…100.
    var hsl: (h: Double, s: Double, l: Double) {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        let l = (mx + mn) / 2
        guard d > 0 else { return (0, 0, l * 100) }
        let s = d / (1 - abs(2 * l - 1))
        var h: Double
        switch mx {
        case r: h = ((g - b) / d).truncatingRemainder(dividingBy: 6)
        case g: h = (b - r) / d + 2
        default: h = (r - g) / d + 4
        }
        h *= 60
        if h < 0 { h += 360 }
        return (h, s * 100, l * 100)
    }
    var hslString: String {
        let v = hsl
        return "hsl(\(Self.num(v.h, 0)), \(Self.num(v.s, 0))%, \(Self.num(v.l, 0))%)"
    }
    var hslaString: String {
        let v = hsl
        return "hsla(\(Self.num(v.h, 0)), \(Self.num(v.s, 0))%, \(Self.num(v.l, 0))%, \(Self.num(a, 2)))"
    }
    var swiftUI: String { "Color(red: \(Self.num(r, 3)), green: \(Self.num(g, 3)), blue: \(Self.num(b, 3))\(a < 1 ? ", opacity: \(Self.num(a, 2))" : ""))" }

    /// Number without trailing zeros: 0.5, 1, 0.25.
    static func num(_ v: Double, _ places: Int) -> String {
        var s = String(format: "%.\(places)f", v)
        if s.contains(".") {
            while s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
        }
        return s == "-0" ? "0" : s
    }

    static func fromHSL(h: Double, s: Double, l: Double, a: Double = 1) -> RGBA {
        let s = min(max(s, 0), 1), l = min(max(l, 0), 1)
        let c = (1 - abs(2 * l - 1)) * s
        let hh = (h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60
        let x = c * (1 - abs(hh.truncatingRemainder(dividingBy: 2) - 1))
        let (r1, g1, b1): (Double, Double, Double) = switch Int(hh) {
        case 0: (c, x, 0)
        case 1: (x, c, 0)
        case 2: (0, c, x)
        case 3: (0, x, c)
        case 4: (x, 0, c)
        default: (c, 0, x)
        }
        let m = l - c / 2
        return RGBA(r: r1 + m, g: g1 + m, b: b1 + m, a: a)
    }

    /// Reads what people paste: `#abc`, `#aabbcc`, `#aabbccdd`, `abc`, `0xaabbcc`, `rgb(1, 2, 3)`,
    /// `rgba(1 2 3 / 50%)`, `hsl(210, 50%, 40%)`, `hsla(…)`, or three bare numbers `12, 34, 56`.
    static func parse(_ input: String) -> RGBA? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: ";", with: "")
        guard !s.isEmpty else { return nil }

        if s.hasPrefix("rgb") || s.hasPrefix("hsl") {
            guard let open = s.firstIndex(of: "("), let close = s.lastIndex(of: ")"), open < close else { return nil }
            let body = s[s.index(after: open)..<close]
            let parts = body.split(whereSeparator: { ", /".contains($0) }).map(String.init)
            guard parts.count == 3 || parts.count == 4 else { return nil }
            let alpha = parts.count == 4 ? fraction(parts[3]) : 1
            guard let a = alpha else { return nil }
            if s.hasPrefix("rgb") {
                guard let r = channel(parts[0]), let g = channel(parts[1]), let b = channel(parts[2]) else { return nil }
                return RGBA(r: r, g: g, b: b, a: a)
            }
            guard let h = Double(parts[0].replacingOccurrences(of: "deg", with: "")),
                  let sat = percent(parts[1]), let lig = percent(parts[2]) else { return nil }
            return fromHSL(h: h, s: sat, l: lig, a: a)
        }

        // Three bare numbers: "12, 34, 56" or "12 34 56".
        let nums = s.split(whereSeparator: { ", ".contains($0) })
        if nums.count == 3, nums.allSatisfy({ Double($0) != nil }) {
            guard let r = channel(String(nums[0])), let g = channel(String(nums[1])), let b = channel(String(nums[2])) else { return nil }
            return RGBA(r: r, g: g, b: b)
        }

        var hex = s
        if hex.hasPrefix("#") { hex.removeFirst() } else if hex.hasPrefix("0x") { hex.removeFirst(2) }
        guard hex.allSatisfy(\.isHexDigit) else { return nil }
        if hex.count == 3 || hex.count == 4 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6 || hex.count == 8, let v = UInt64(hex, radix: 16) else { return nil }
        if hex.count == 8 {
            return RGBA(r: Double((v >> 24) & 0xFF) / 255, g: Double((v >> 16) & 0xFF) / 255,
                        b: Double((v >> 8) & 0xFF) / 255, a: Double(v & 0xFF) / 255)
        }
        return RGBA(hex: UInt32(v))
    }

    /// "128" → 128/255; "50%" → 0.5.
    private static func channel(_ s: String) -> Double? {
        if s.hasSuffix("%") { return percent(s) }
        guard let v = Double(s), v >= 0, v <= 255 else { return nil }
        return v / 255
    }
    private static func percent(_ s: String) -> Double? {
        guard let v = Double(s.replacingOccurrences(of: "%", with: "")), v >= 0, v <= 100 else { return nil }
        return v / 100
    }
    /// Alpha: "0.5" or "50%".
    private static func fraction(_ s: String) -> Double? {
        if s.hasSuffix("%") { return percent(s) }
        guard let v = Double(s), v >= 0, v <= 1 else { return nil }
        return v
    }
}

// MARK: - Colour page

/// Pick a colour (system picker or the screen eyedropper), paste one in any format, and copy it out as
/// HEX, RGB, HSL or SwiftUI. Also shows WCAG contrast against white and black, and recent colours.
struct ColourHelperView: View {
    @AppStorage("helpers.colour.current") private var currentHex = "#3B82F6FF"
    @AppStorage("helpers.colour.recent") private var recentCSV = ""
    @State private var input = ""
    @State private var inputBad = false
    @State private var copied: String?

    private var colour: RGBA { RGBA.parse(currentHex) ?? RGBA(hex: 0x3B82F6) }
    private var recent: [String] { recentCSV.split(separator: ",").map(String.init) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                pickCard
                formatsCard
                contrastCard
                if !recent.isEmpty { recentCard }
            }
            .padding(Space.xl)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.pane)
    }

    // MARK: Cards

    private var pickCard: some View {
        HelperCard(title: "Pick or paste") {
            HStack(alignment: .top, spacing: Space.l) {
                ZStack {
                    Checkerboard().clipShape(.rect(cornerRadius: Radius.card))
                    RoundedRectangle(cornerRadius: Radius.card).fill(colour.color)
                }
                .frame(width: 96, height: 96)
                .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Theme.sep))

                VStack(alignment: .leading, spacing: Space.s) {
                    HStack(spacing: Space.s) {
                        ColorPicker("Colour", selection: Binding(get: { colour.color }, set: { c in
                            if let v = RGBA(NSColor(c)) { set(v, remember: false) }
                        }), supportsOpacity: true)
                        .labelsHidden()
                        .help("Open the system colour picker")
                        Button { sampleScreen() } label: { Label("Pick from Screen", systemImage: "eyedropper") }
                            .buttonStyle(.dsSecondary)
                            .help("Eyedropper: click anywhere on screen to take its colour")
                        Button { remember(colour) } label: { Label("Save to Recent", systemImage: "plus") }
                            .buttonStyle(.dsPlain)
                    }
                    HStack(spacing: Space.s) {
                        TextField("Paste a colour: #1e90ff, rgb(30, 144, 255), hsl(210 100% 56%)…", text: $input)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .onSubmit(applyInput)
                            .onChange(of: input) { _, v in
                                if let c = RGBA.parse(v) { inputBad = false; set(c, remember: false) }
                                else { inputBad = !v.trimmingCharacters(in: .whitespaces).isEmpty }
                            }
                        if inputBad {
                            Text("Not a colour").font(.dsSmall).foregroundStyle(Tag.red.ink)
                        }
                    }
                    HStack(spacing: Space.s) {
                        Text("Opacity").font(.dsSmall).foregroundStyle(Theme.ink2)
                        Slider(value: Binding(get: { colour.a }, set: { a in var c = colour; c.a = a; set(c, remember: false) }), in: 0...1)
                            .frame(maxWidth: 260)
                        Text("\(Int((colour.a * 100).rounded()))%").font(.dsMonoSmall).foregroundStyle(Theme.ink2).frame(width: 40, alignment: .trailing)
                    }
                }
            }
            .padding(Space.l)
        }
    }

    private var formatsCard: some View {
        let c = colour
        var rows: [(String, String)] = [("HEX", c.hex)]
        if c.a < 1 { rows.append(("HEX + alpha", c.hexAlpha)) }
        rows += [("RGB", c.rgbString), ("RGBA", c.rgbaString), ("HSL", c.hslString), ("HSLA", c.hslaString), ("SwiftUI", c.swiftUI)]
        return HelperCard(title: "Formats", trailing: copied.map { "Copied \($0)" }) {
            ForEach(Array(rows.enumerated()), id: \.element.0) { i, row in
                if i > 0 { Divider() }
                HStack(spacing: Space.s) {
                    Text(row.0).font(.dsSmall).foregroundStyle(Theme.ink2).frame(width: 90, alignment: .leading)
                    Text(verbatim: row.1).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(Theme.ink)
                        .textSelection(.enabled).lineLimit(1)
                    Spacer()
                    Button { copyValue(row.0, row.1) } label: { Image(systemName: copied == row.0 ? "checkmark" : "doc.on.doc") }
                        .buttonStyle(.borderless).foregroundStyle(Theme.ink2)
                        .help("Copy \(row.1)")
                }
                .padding(.horizontal, Space.l).frame(height: Metric.rowDense)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { copyValue(row.0, row.1) }
            }
        }
    }

    private var contrastCard: some View {
        HelperCard(title: "Contrast (WCAG)") {
            HStack(spacing: Space.l) {
                contrastTile(on: 0xFFFFFF, name: "on white")
                contrastTile(on: 0x000000, name: "on black")
            }
            .padding(Space.l)
        }
    }

    private func contrastTile(on bg: UInt32, name: String) -> some View {
        let ratio = ThemeSeed.contrast(colour.rgb24, bg)
        return HStack(spacing: Space.m) {
            Text("Aa").font(.system(size: 22, weight: .semibold)).foregroundStyle(RGBA(hex: colour.rgb24).color)
                .frame(width: 64, height: 48)
                .background(RGBA(hex: bg).color, in: .rect(cornerRadius: Radius.card))
                .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Theme.sep))
            VStack(alignment: .leading, spacing: 4) {
                Text("\(RGBA.num(ratio, 2)):1 \(name)").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                HStack(spacing: 4) {
                    TagPill(text: "AA \(ratio >= 4.5 ? "✓" : "✗")", tag: ratio >= 4.5 ? .green : .red)
                    TagPill(text: "AAA \(ratio >= 7 ? "✓" : "✗")", tag: ratio >= 7 ? .green : .red)
                    TagPill(text: "Large \(ratio >= 3 ? "✓" : "✗")", tag: ratio >= 3 ? .green : .red)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var recentCard: some View {
        HelperCard(title: "Recent", trailing: nil) {
            HStack(spacing: Space.s) {
                ForEach(recent, id: \.self) { h in
                    if let c = RGBA.parse(h) {
                        Button { set(c, remember: false); input = "" } label: {
                            ZStack {
                                Checkerboard()
                                Rectangle().fill(c.color)
                            }
                            .frame(width: 30, height: 30)
                            .clipShape(.rect(cornerRadius: Radius.tag))
                            .overlay(RoundedRectangle(cornerRadius: Radius.tag).strokeBorder(h == currentHex ? Theme.ink : Theme.sep, lineWidth: h == currentHex ? 2 : 1))
                        }
                        .buttonStyle(.plain)
                        .help(c.a < 1 ? c.hexAlpha : c.hex)
                        .contextMenu {
                            Button("Copy \(c.hex)") { copy(c.hex) }
                            Button("Remove") { recentCSV = recent.filter { $0 != h }.joined(separator: ",") }
                        }
                    }
                }
                Spacer()
                Button("Clear") { recentCSV = "" }.buttonStyle(.dsPlain)
            }
            .padding(Space.l)
        }
    }

    // MARK: Actions

    private func set(_ c: RGBA, remember keep: Bool) {
        currentHex = c.hexAlpha
        if keep { remember(c) }
    }

    private func applyInput() {
        if let c = RGBA.parse(input) { set(c, remember: true); inputBad = false } else { inputBad = true }
    }

    private func remember(_ c: RGBA) {
        let h = c.hexAlpha
        recentCSV = ([h] + recent.filter { $0 != h }).prefix(16).joined(separator: ",")
    }

    private func copyValue(_ label: String, _ value: String) {
        copy(value)
        remember(colour)
        copied = label
        Task { try? await Task.sleep(for: .seconds(1.5)); if copied == label { copied = nil } }
    }

    private func sampleScreen() {
        NSColorSampler().show { ns in
            guard let ns, let c = RGBA(ns) else { return }
            Task { @MainActor in
                set(c, remember: true)
                input = ""
            }
        }
    }
}

/// A titled card, like Today's.
private struct HelperCard<Content: View>: View {
    let title: String
    var trailing: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink2)
                Spacer()
                if let trailing { Text(trailing).font(.dsSmall).foregroundStyle(Theme.ink3) }
            }
            DSCard { content }
        }
    }
}

/// Grey checks behind a swatch, so transparency shows.
private struct Checkerboard: View {
    var body: some View {
        Canvas { ctx, size in
            let s: CGFloat = 8
            for row in 0..<Int(ceil(size.height / s)) {
                for col in 0..<Int(ceil(size.width / s)) where (row + col) % 2 == 0 {
                    ctx.fill(Path(CGRect(x: CGFloat(col) * s, y: CGFloat(row) * s, width: s, height: s)), with: .color(.gray.opacity(0.25)))
                }
            }
        }
    }
}
