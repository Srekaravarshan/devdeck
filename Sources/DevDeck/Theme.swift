import AppKit
import SwiftUI

// MARK: - Tokens (light / dark)

extension Color {
    fileprivate init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }

    fileprivate init(lightA: UInt32, _ la: CGFloat, darkA: UInt32, _ da: CGFloat) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = dark ? darkA : lightA
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: dark ? da : la)
        })
    }
}

enum Theme {
    static let ink = Color(light: 0x37352F, dark: 0xE3E3E1)
    static let ink2 = Color(light: 0x6F6E69, dark: 0x9B9B98)
    static let ink3 = Color(light: 0xADACA8, dark: 0x5A5A58)
    static let group = Color(light: 0xFBFBFA, dark: 0x1D1D1D)
    static let log = Color(light: 0xFBFBFA, dark: 0x161616)
    static let fill = Color(light: 0xEFEFED, dark: 0x2A2A2A)
    static let stderr = Color(light: 0xB35A11, dark: 0xEBA867)
    static let red = Color(light: 0xE03E3E, dark: 0xE5554F)

    // v2 design tokens (component sheet, DevDeck v2)
    static let page = Color(light: 0xFFFFFF, dark: 0x191919)
    static let side = Color(light: 0xF7F7F5, dark: 0x202020)
    static let code = Color(light: 0xF7F6F3, dark: 0x232323)
    static let menu = Color(light: 0xFFFFFF, dark: 0x252525)
    static let ctl = Color(light: 0xFFFFFF, dark: 0x252525)
    static let accent = Color(light: 0x2383E2, dark: 0x2383E2)
    static let accentInk = Color(light: 0x1C6CC4, dark: 0x5CA3EE)
    static let green = Color(light: 0x4F9768, dark: 0x4DAB76)
    static let orange = Color(light: 0xD9730D, dark: 0xE08A3C)
    static let blue = Color(light: 0x2E7CD6, dark: 0x4A94E5)
    static let grey = Color(light: 0x9B9A97, dark: 0x7F7F7D)
    /// Hairlines and tints, as opacity over ink (rgba in the design).
    static let sep = Color(lightA: 0x37352F, 0.09, darkA: 0xFFFFFF, 0.08)
    static let sep2 = Color(lightA: 0x37352F, 0.16, darkA: 0xFFFFFF, 0.14)
    static let hover = Color(lightA: 0x37352F, 0.06, darkA: 0xFFFFFF, 0.055)
    static let sel = Color(lightA: 0x37352F, 0.08, darkA: 0xFFFFFF, 0.085)
    static let seg = Color(lightA: 0x37352F, 0.06, darkA: 0xFFFFFF, 0.055)
    static let ctlBorder = Color(lightA: 0x37352F, 0.16, darkA: 0xFFFFFF, 0.13)
    static let accentBg = Color(lightA: 0x2383E2, 0.08, darkA: 0x2383E2, 0.15)
    static let scrim = Color(lightA: 0x0F0F0F, 0.12, darkA: 0x000000, 0.4)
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

    static let green = Tag(fill: Color(light: 0xE6F1E8, dark: 0x1F2E25), ink: Color(light: 0x2B6B3F, dark: 0x7CC497))
    static let orange = Tag(fill: Color(light: 0xFAEDE0, dark: 0x362818), ink: Color(light: 0x8C4A12, dark: 0xEBA867))
    static let red = Tag(fill: Color(light: 0xFCE8E6, dark: 0x3A1F1D), ink: Color(light: 0xA8302A, dark: 0xF08A84))
    static let blue = Tag(fill: Color(light: 0xE5EFF9, dark: 0x1C2A3A), ink: Color(light: 0x1F5E9E, dark: 0x7DB3EE))
    static let grey = Tag(fill: Color(light: 0xEFEFED, dark: 0x2A2A2A), ink: Color(light: 0x5F5E5A, dark: 0xA9A9A6))
    static let yellow = Tag(fill: Color(light: 0xFBF3D5, dark: 0x332C14), ink: Color(light: 0x7A5D00, dark: 0xE3C65E))
    static let purple = Tag(fill: Color(light: 0xF0E9F8, dark: 0x2B2236), ink: Color(light: 0x6440A0, dark: 0xC3A4EE))
    static let pink = Tag(fill: Color(light: 0xFBE8F1, dark: 0x382030), ink: Color(light: 0x9C2E66, dark: 0xF09AC4))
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
