import SwiftUI

// Shared v2 components, built from the "Component sheet & SwiftUI notes" board of the DevDeck v2 design.
// One status vocabulary everywhere: shape + colour + word. Every piece has a dark value via Theme tokens.

// MARK: - Glyphs

/// The five state shapes used by services and pipeline stages, drawn to match the design (10 pt box).
enum StateShape {
    case filled        // running / done
    case ring          // stopped / not yet
    case ringDot       // elsewhere / current
    case triangle      // attention / blocked
    case diamond       // error / failed
    case dashedRing    // checking
    case dash          // not applicable
}

struct StateGlyph: View {
    let shape: StateShape
    var color: Color
    var size: CGFloat = 10

    var body: some View {
        Canvas { ctx, sz in
            let s = sz.width / 10
            switch shape {
            case .filled:
                ctx.fill(Path(ellipseIn: CGRect(x: 1 * s, y: 1 * s, width: 8 * s, height: 8 * s)), with: .color(color))
            case .ring:
                ctx.stroke(Path(ellipseIn: CGRect(x: 1.5 * s, y: 1.5 * s, width: 7 * s, height: 7 * s)), with: .color(color), lineWidth: 1.6 * s)
            case .ringDot:
                ctx.stroke(Path(ellipseIn: CGRect(x: 1.5 * s, y: 1.5 * s, width: 7 * s, height: 7 * s)), with: .color(color), lineWidth: 1.6 * s)
                ctx.fill(Path(ellipseIn: CGRect(x: 3.5 * s, y: 3.5 * s, width: 3 * s, height: 3 * s)), with: .color(color))
            case .triangle:
                var p = Path()
                p.move(to: CGPoint(x: 5 * s, y: 0.7 * s)); p.addLine(to: CGPoint(x: 9.5 * s, y: 9 * s)); p.addLine(to: CGPoint(x: 0.5 * s, y: 9 * s)); p.closeSubpath()
                ctx.fill(p, with: .color(color))
            case .diamond:
                let r = Path(roundedRect: CGRect(x: 1.85 * s, y: 1.85 * s, width: 6.3 * s, height: 6.3 * s), cornerRadius: 1 * s)
                ctx.fill(r.applying(CGAffineTransform(translationX: 5 * s, y: 5 * s).rotated(by: .pi / 4).translatedBy(x: -5 * s, y: -5 * s)), with: .color(color))
            case .dashedRing:
                ctx.stroke(Path(ellipseIn: CGRect(x: 1.5 * s, y: 1.5 * s, width: 7 * s, height: 7 * s)), with: .color(color),
                           style: StrokeStyle(lineWidth: 1.4 * s, dash: [2 * s, 1.7 * s]))
            case .dash:
                ctx.fill(Path(CGRect(x: 1 * s, y: 4.25 * s, width: 8 * s, height: 1.5 * s)), with: .color(color))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension ProbeResult.Kind {
    var shape: StateShape {
        switch self {
        case .running: .filled
        case .stopped: .ring
        case .partial: .triangle
        case .error: .diamond
        case .elsewhere: .ringDot
        case .unknown: .dashedRing
        }
    }

    var glyphColor: Color {
        switch self {
        case .running: Theme.green
        case .partial: Theme.orange
        case .error: Theme.red
        case .elsewhere: Theme.blue
        case .stopped, .unknown: Theme.grey
        }
    }
}

// MARK: - Buttons

/// Design buttons: primary (accent fill), secondary (control with hairline), plain (hover only).
struct DSButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, plain, destructive }
    var kind: Kind = .secondary
    var large = false

    func makeBody(configuration: Configuration) -> some View {
        DSButtonBody(configuration: configuration, kind: kind, large: large)
    }
}

private struct DSButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: DSButtonStyle.Kind
    let large: Bool
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false

    var body: some View {
        configuration.label
            .font(.system(size: large ? 13 : 12, weight: .medium))
            .lineLimit(1)
            .foregroundStyle(foreground)
            .padding(.horizontal, large ? 12 : 8)
            .frame(height: large ? Metric.button : Metric.smallButton)
            .background(background, in: .rect(cornerRadius: Radius.tag))
            .overlay {
                if kind == .secondary { RoundedRectangle(cornerRadius: Radius.tag).strokeBorder(Theme.ctlBorder) }
            }
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.38)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
    }

    private var foreground: Color {
        switch kind {
        case .primary, .destructive: .white
        case .secondary, .plain: Theme.ink
        }
    }

    private var background: Color {
        switch kind {
        case .primary: Theme.accent
        case .destructive: Theme.red
        case .secondary: hover && enabled ? Theme.hover : Theme.ctl
        case .plain: hover && enabled ? Theme.hover : .clear
        }
    }
}

extension ButtonStyle where Self == DSButtonStyle {
    static var dsPrimary: DSButtonStyle { DSButtonStyle(kind: .primary) }
    static var dsSecondary: DSButtonStyle { DSButtonStyle(kind: .secondary) }
    static var dsPlain: DSButtonStyle { DSButtonStyle(kind: .plain) }
}

// MARK: - Tags

/// Tinted 20 pt tag: the base of Jira, fix state, PR, repo and plate-stage pills.
struct TagPill: View {
    let text: String
    var tag: Tag = .grey
    var systemImage: String? = nil
    var shape: StateShape? = nil
    var mono = false

    var body: some View {
        HStack(spacing: shape == nil && systemImage == nil ? 0 : 5) {
            if let shape { StateGlyph(shape: shape, color: tag.ink, size: 8) }
            if let systemImage { Image(systemName: systemImage).font(.system(size: 10, weight: .semibold)) }
            Text(verbatim: text).lineLimit(1)
        }
        .font(mono ? .dsMonoSmall : .system(size: 12, weight: .medium))
        .foregroundStyle(tag.ink)
        .padding(.horizontal, 7)
        .frame(height: Metric.tag)
        .background(tag.fill, in: .rect(cornerRadius: Radius.tag))
        .fixedSize()
    }
}

/// Jira status tag, coloured by workflow position.
struct JiraPill: View {
    let status: String
    var body: some View { TagPill(text: status, tag: jiraPillTag(status)) }
}

func jiraPillTag(_ status: String) -> Tag {
    let s = status.lowercased()
    if s.contains("reopen") { return .orange }
    if s.contains("ready for release") || s.contains("done") || s.contains("closed") || s.contains("released") { return .green }
    if s.contains("progress") || s.contains("review") || s.contains("qa") || s.contains("test") { return .blue }
    return .grey
}

/// Priority: Urgent is a red "!" square; High/Medium/Low are signal bars.
struct PriorityMark: View {
    let priority: String?
    var showLabel = false

    var body: some View {
        HStack(spacing: 5) {
            mark.frame(width: 14, height: 14)
            if showLabel, let priority { Text(priority).font(.dsSmall).foregroundStyle(Theme.ink) }
        }
        .help(priority ?? "No priority")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(priority ?? "No priority")
    }

    @ViewBuilder private var mark: some View {
        switch priority?.lowercased() {
        case "urgent", "highest", "blocker":
            Text("!").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                .frame(width: 14, height: 14).background(Theme.red, in: .rect(cornerRadius: 3))
        case "high": bars(3)
        case "medium": bars(2)
        case "low", "lowest": bars(1)
        default: Rectangle().fill(Theme.ink3).frame(width: 8, height: 1.5)
        }
    }

    private func bars(_ on: Int) -> some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            ForEach(0..<3, id: \.self) { i in
                RoundedRectangle(cornerRadius: 0.75)
                    .fill(i < on ? Theme.ink2 : Theme.sep2)
                    .frame(width: 3, height: CGFloat(5 + i * 3))
            }
        }
    }
}

/// Test-effort meter: five 3×8 bars on a segment tint, label optional.
struct EffortMeter: View {
    let effort: Effort
    var showLabel = true

    var body: some View {
        HStack(spacing: 5) {
            HStack(spacing: 1.5) {
                ForEach(0..<5, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(i <= effort.order ? Theme.ink2 : Theme.sep2)
                        .frame(width: 3, height: 8)
                }
            }
            if showLabel { Text(effort.label).font(.dsSmall).foregroundStyle(Theme.ink) }
        }
        .padding(.horizontal, 6)
        .frame(height: Metric.tag)
        .background(Theme.seg, in: .rect(cornerRadius: Radius.tag))
        .fixedSize()
        .help("Test effort: \(effort.label)")
    }
}

/// Fix state of a bug: no fix yet, PR open, fixed.
enum FixState: String, CaseIterable {
    case none, prOpen, fixed
    var label: String { switch self { case .none: "No fix"; case .prOpen: "PR open"; case .fixed: "Fixed" } }
    var tag: Tag { switch self { case .none: .grey; case .prOpen: .blue; case .fixed: .green } }
    var shape: StateShape { switch self { case .none: .ring; case .prOpen: .ringDot; case .fixed: .filled } }
}

struct FixStatePill: View {
    let state: FixState
    var body: some View { TagPill(text: state.label, tag: state.tag, shape: state.shape) }
}

/// PR chip: repo#number in mono, tinted by state (merged green, open blue, changes/CI red, draft/closed grey).
struct PRPill: View {
    enum State { case open, merged, failing, draft }
    let repo: String
    let number: Int
    var state: State = .open
    var url: String? = nil

    var body: some View {
        TagPill(text: "\(repo)#\(number)", tag: tag, mono: true)
            .contentShape(Rectangle())
            .textSelection(.disabled)   // selectable text would swallow the row's click
            .onTapGesture { openURL(url) }
            .help(url ?? "\(repo)#\(number)")
            .accessibilityAddTraits(url == nil ? [] : .isLink)
    }

    private var tag: Tag {
        switch state {
        case .open: .blue
        case .merged: .green
        case .failing: .red
        case .draft: .grey
        }
    }
}

struct RepoPill: View {
    let repo: String
    var body: some View { TagPill(text: repo, tag: .grey, mono: true) }
}

/// Where a bug on the plate is. Order matters: the board columns follow it.
enum PlateStage: String, CaseIterable, Codable, Identifiable {
    case picked, reproducing, fixing, inReview, inSquad, onStaging, inRelease, shipped, blocked, dropped
    var id: String { rawValue }

    var label: String {
        switch self {
        case .picked: "Picked"
        case .reproducing: "Reproducing"
        case .fixing: "Fixing"
        case .inReview: "In review"
        case .inSquad: "In squad"
        case .onStaging: "On staging"
        case .inRelease: "In release"
        case .shipped: "Shipped"
        case .blocked: "Blocked"
        case .dropped: "Dropped"
        }
    }

    var tag: Tag {
        switch self {
        case .picked: .grey
        case .reproducing, .fixing, .inReview: .blue
        case .inSquad, .onStaging, .inRelease: .blue
        case .shipped: .green
        case .blocked: .orange
        case .dropped: .grey
        }
    }

    /// The board's columns (Blocked and Dropped show as flags on cards, not columns).
    static let boardColumns: [PlateStage] = [.picked, .reproducing, .fixing, .inReview, .inSquad, .onStaging, .inRelease]
}

struct PlateStagePill: View {
    let stage: PlateStage
    var body: some View { TagPill(text: stage.label, tag: stage.tag) }
}

// MARK: - Pipeline strip

/// Branch → PR → Review → Squad → Staging → Release → Shipped, one glyph per stage joined by hairlines.
enum PipelineStep: String, CaseIterable {
    case branch, pr, review, squad, staging, release, shipped
    var label: String {
        switch self {
        case .branch: "Branch"
        case .pr: "PR"
        case .review: "Review"
        case .squad: "Squad"
        case .staging: "Staging"
        case .release: "Release"
        case .shipped: "Shipped"
        }
    }
}

enum StepState {
    case done, current, blocked, failed, notYet, notApplicable

    var shape: StateShape {
        switch self {
        case .done: .filled
        case .current: .ringDot
        case .blocked: .triangle
        case .failed: .diamond
        case .notYet: .ring
        case .notApplicable: .dash
        }
    }

    var color: Color {
        switch self {
        case .done: Theme.green
        case .current: Theme.blue
        case .blocked: Theme.orange
        case .failed: Theme.red
        case .notYet: Theme.grey
        case .notApplicable: Theme.ink3
        }
    }

    var word: String {
        switch self {
        case .done: "done"
        case .current: "current"
        case .blocked: "blocked"
        case .failed: "failed"
        case .notYet: "not yet"
        case .notApplicable: "not applicable"
        }
    }
}

struct PipelineStrip: View {
    let states: [PipelineStep: StepState]
    var showLabels = true

    private func state(_ s: PipelineStep) -> StepState { states[s] ?? .notYet }

    var body: some View {
        VStack(spacing: 4) {
            if showLabels {
                HStack(spacing: 0) {
                    ForEach(PipelineStep.allCases, id: \.self) { s in
                        Text(s.label).font(.dsCaption).foregroundStyle(Theme.ink2).frame(maxWidth: .infinity)
                    }
                }
            }
            HStack(spacing: 0) {
                ForEach(Array(PipelineStep.allCases.enumerated()), id: \.element) { i, s in
                    let st = state(s)
                    HStack(spacing: 3) {
                        line(i == 0 ? .clear : lineColor(i - 1))
                        if st == .notApplicable {
                            Rectangle().fill(Theme.ink3).frame(width: 8, height: 1.5)
                        } else {
                            StateGlyph(shape: st.shape, color: st.color, size: 10)
                        }
                        line(i == PipelineStep.allCases.count - 1 ? .clear : lineColor(i))
                    }
                    .frame(maxWidth: .infinity)
                    .help("\(s.label): \(st.word)")
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PipelineStep.allCases.map { "\($0.label) \(state($0).word)" }.joined(separator: ", "))
    }

    /// The hairline after step i is green when step i is done.
    private func lineColor(_ i: Int) -> Color { state(PipelineStep.allCases[i]) == .done ? Theme.green : Theme.sep2 }

    private func line(_ c: Color) -> some View { Rectangle().fill(c).frame(height: 1.5).frame(maxWidth: .infinity) }
}

// MARK: - Filter bar pieces

/// A set filter: "Effort | is any of | Easy, Medium | ×".
struct FilterChip: View {
    let field: String
    var op: String = "is any of"
    let value: String
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            segment(field, Theme.ink2)
            Divider().frame(height: 22)
            segment(op, Theme.ink2)
            Divider().frame(height: 22)
            segment(value, Theme.ink)
            Divider().frame(height: 22)
            Button(action: onRemove) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.ink2)
                    .frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.dsPlain)
            .accessibilityLabel("Remove filter")
        }
        .font(.dsSmall)
        .lineLimit(1)
        .overlay(RoundedRectangle(cornerRadius: Radius.tag).strokeBorder(Theme.sep2))
        .fixedSize()
    }

    private func segment(_ t: String, _ c: Color) -> some View {
        Text(t).foregroundStyle(c).padding(.horizontal, 7).frame(height: 22)
    }
}

/// Rounded quick filter / saved view toggle ("Quick wins", "Urgent").
struct ToggleChip: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            Text(title).font(.dsSmall).lineLimit(1)
                .foregroundStyle(isOn ? Theme.ink : Theme.ink2)
                .padding(.horizontal, 8).frame(height: 22)
                .background(isOn ? Theme.sel : .clear, in: Capsule())
                .overlay(Capsule().strokeBorder(isOn ? Theme.sep2 : Theme.sep))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// "Group Area ⌄" / "Sort Easiest first ⌄" menu.
struct ValueMenu<Value: Hashable>: View {
    let title: String
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        Menu {
            ForEach(options, id: \.0) { opt in
                Button { selection = opt.0 } label: {
                    if opt.0 == selection { Label(opt.1, systemImage: "checkmark") } else { Text(opt.1) }
                }
            }
        } label: {
            (Text(title + " ").foregroundColor(Theme.ink2) + Text(options.first { $0.0 == selection }?.1 ?? "").foregroundColor(Theme.ink))
                .font(.dsSmall)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
        .fixedSize()
    }
}

/// The 38 pt bar that holds the Filter menu, chips, toggles, and Group/Sort on the right.
struct FilterBarShell<Leading: View, Trailing: View>: View {
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: Space.xs) {
            leading
            Spacer(minLength: Space.s)
            trailing
        }
        .padding(.horizontal, Space.m)
        .frame(height: Metric.filterBar)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.sep).frame(height: 1) }
    }
}

// MARK: - Release header

/// Group header for a release: branch, countdown tag (orange under 24 h, red when passed), dates, item count.
struct ReleaseHeader: View {
    let name: String
    let cutoff: Date?
    let ships: Date?
    var itemCount: Int? = nil
    var note: String? = nil
    var now = Date()

    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: "flag").font(.system(size: 11)).foregroundStyle(Theme.ink2)
            Text(verbatim: name).font(.dsMono).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle).copyable(name)
            if let cutoff {
                TagPill(text: Self.countdown(to: cutoff, now: now), tag: Self.urgency(cutoff, now: now), systemImage: "clock")
            }
            Text(note ?? dates).font(.dsSmall).foregroundStyle(Theme.ink2).lineLimit(1)
            Spacer(minLength: Space.s)
            if let itemCount { Text(plural(itemCount, "item")).font(.dsCaption).foregroundStyle(Theme.ink2) }
        }
        .padding(.leading, Space.l).padding(.trailing, Space.m)
        .frame(height: 32)
        .background(Theme.group)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.sep).frame(height: 1) }
    }

    private var dates: String {
        var parts: [String] = []
        if let cutoff { parts.append("cutoff \(Self.cutoffText(cutoff, now: now))") }
        if let ships { parts.append("ships \(ships.formatted(.dateTime.day().month(.abbreviated)))") }
        return parts.joined(separator: " · ")
    }

    static func urgency(_ cutoff: Date, now: Date = Date()) -> Tag {
        let left = cutoff.timeIntervalSince(now)
        if left < 0 { return .red }
        if left < 24 * 3600 { return .orange }
        return .grey
    }

    /// "9 h", "2 d", "passed".
    static func countdown(to cutoff: Date, now: Date = Date()) -> String {
        let left = cutoff.timeIntervalSince(now)
        if left < 0 { return "passed" }
        if left < 3600 { return "\(max(1, Int(left / 60))) min" }
        if left < 24 * 3600 { return "\(Int(left / 3600)) h" }
        return "\(Int((left / 86400).rounded(.down))) d"
    }

    /// "today 23:59", "Fri 11 Dec".
    static func cutoffText(_ d: Date, now: Date = Date()) -> String {
        if Calendar.current.isDate(d, inSameDayAs: now) { return "today \(d.formatted(date: .omitted, time: .shortened))" }
        return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}

// MARK: - Kanban card

/// Plate card: key + effort, two-line title, optional blocker line, one next-step button + age, worktree.
struct KanbanCard: View {
    let key: String
    let title: String
    var effort: Effort? = nil
    var urgent = false
    var blocker: String? = nil
    var nextStep: String? = nil
    var age: String? = nil
    var worktree: String? = nil
    var isNew = false
    var selected = false
    var onNext: () -> Void = {}

    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 5) {
                if urgent { PriorityMark(priority: "Urgent") }
                Text(title).font(.dsSmall.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(2).lineSpacing(1)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let effort { EffortMeter(effort: effort, showLabel: false) }
            }
            if title != key {
                Text(verbatim: key).font(.dsCaption.monospaced()).foregroundStyle(Theme.ink3).lineLimit(1).padding(.top, 2)
            }
            Color.clear.frame(height: 6)
            if let blocker {
                HStack(spacing: 5) {
                    StateGlyph(shape: .triangle, color: Theme.orange, size: 9)
                    Text(blocker).lineLimit(1)
                }
                .font(.dsCaption).foregroundStyle(Tag.orange.ink).padding(.bottom, 4)
            }
            HStack(spacing: Space.xs) {
                if let nextStep { Button(nextStep, action: onNext).buttonStyle(.dsPrimary) }
                Spacer(minLength: 0)
                if isNew { Text("new").font(.dsCaption).foregroundStyle(Theme.accentInk) }
                else if let age { Text(age).font(.dsCaption).foregroundStyle(Theme.ink2) }
            }
            if let worktree {
                Label(worktree, systemImage: "arrow.triangle.branch")
                    .labelStyle(.titleAndIcon).font(.dsCaption).foregroundStyle(Theme.ink2).lineLimit(1)
                    .padding(.top, 5)
            }
        }
        .padding(.vertical, 8).padding(.leading, 9).padding(.trailing, 8)
        .background(hover ? Theme.side : Theme.page, in: .rect(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(selected ? Theme.accent : Theme.sep, lineWidth: selected ? 1.5 : 1))
        .onHover { hover = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(key) \(title)")
    }
}

// MARK: - Confirm sheet

/// One row in a gate / dry-run table.
struct GateItem: Identifiable {
    let id = UUID()
    let ok: StepState
    let name: String
    let detail: String
}

/// The confirm sheet: icon + question + summary, dry-run gate table, exact command, Cancel / Confirm (⌘⏎).
/// Confirm stays disabled until the dry run passes for these inputs.
struct ConfirmSheet<Extra: View>: View {
    let systemImage: String
    let title: String
    let summary: String
    var dryRunState: StepState? = nil      // nil: no dry run for this action
    var dryRunTitle: String = "Dry run passed"
    var dryRunWhen: String = "just now"
    var gates: [GateItem] = []
    let command: String
    let confirmTitle: String
    var destructive = false
    var canConfirm = true
    @ViewBuilder var extra: Extra
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: Space.m) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(destructive ? Tag.red.ink : Theme.accentInk)
                    .frame(width: 32, height: 32)
                    .background(destructive ? Tag.red.fill : Theme.accentBg, in: .rect(cornerRadius: Radius.card))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(summary).font(.dsSmall).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, Space.xl).padding(.top, 18).padding(.bottom, 14)

            extra
                .padding(.horizontal, Space.xl).padding(.bottom, Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let dryRunState {
                VStack(spacing: 0) {
                    HStack(spacing: Space.s) {
                        StateGlyph(shape: dryRunState.shape, color: dryRunState.color, size: 9)
                        Text(dryRunTitle).fontWeight(.medium)
                        Text(dryRunWhen).foregroundStyle(Theme.ink2)
                        Spacer()
                    }
                    .padding(.horizontal, Space.sm).frame(height: 30)
                    .background(Theme.group)
                    ForEach(gates) { g in
                        Divider()
                        HStack(spacing: Space.s) {
                            StateGlyph(shape: g.ok.shape, color: g.ok.color, size: 9).frame(width: 14)
                            Text(g.name).frame(width: 150, alignment: .leading)
                            Text(g.detail).foregroundStyle(Theme.ink2).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, Space.sm).frame(minHeight: 28)
                    }
                }
                .font(.dsSmall)
                .clipShape(.rect(cornerRadius: Radius.tag))
                .overlay(RoundedRectangle(cornerRadius: Radius.tag).strokeBorder(Theme.sep))
                .padding(.horizontal, Space.xl).padding(.top, 6).padding(.bottom, Space.m)
            }

            (Text("$ ").foregroundColor(Theme.ink2) + Text(verbatim: command).foregroundColor(Theme.ink))
                .font(.system(size: 11.5, design: .monospaced))
                .lineSpacing(2)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.sm).padding(.vertical, Space.s)
                .background(Theme.code, in: .rect(cornerRadius: Radius.tag))
                .padding(.horizontal, Space.xl).padding(.top, 4).padding(.bottom, Space.m)

            HStack(spacing: Space.s) {
                Text("⎋ Cancel").font(.dsCaption).foregroundStyle(Theme.ink2)
                Spacer()
                Button("Cancel", action: onCancel).buttonStyle(DSButtonStyle(kind: .secondary, large: true))
                    .keyboardShortcut(.cancelAction)
                Button(confirmTitle, action: onConfirm)
                    .buttonStyle(DSButtonStyle(kind: destructive ? .destructive : .primary, large: true))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!canConfirm)
                Text("⌘⏎").font(.dsCaption).foregroundStyle(Theme.ink2)
            }
            .padding(.horizontal, Space.l).padding(.vertical, Space.m)
            .background(Theme.side)
            .overlay(alignment: .top) { Rectangle().fill(Theme.sep).frame(height: 1) }
        }
        .frame(width: 540)
        .background(Theme.menu)
    }
}

extension ConfirmSheet where Extra == EmptyView {
    init(systemImage: String, title: String, summary: String, dryRunState: StepState? = nil, dryRunTitle: String = "Dry run passed",
         dryRunWhen: String = "just now", gates: [GateItem] = [], command: String, confirmTitle: String, destructive: Bool = false,
         canConfirm: Bool = true, onCancel: @escaping () -> Void, onConfirm: @escaping () -> Void) {
        self.init(systemImage: systemImage, title: title, summary: summary, dryRunState: dryRunState, dryRunTitle: dryRunTitle,
                  dryRunWhen: dryRunWhen, gates: gates, command: command, confirmTitle: confirmTitle, destructive: destructive,
                  canConfirm: canConfirm, extra: { EmptyView() }, onCancel: onCancel, onConfirm: onConfirm)
    }
}

// MARK: - Job tile, error banner, empty state, freshness

struct JobTile: View {
    enum State { case running, failed, done }
    let title: String
    let detail: String
    var state: State = .running
    var actionTitle: String? = nil
    var action: () -> Void = {}

    var body: some View {
        HStack(spacing: Space.sm) {
            Group {
                switch state {
                case .running: ProgressView().controlSize(.small)
                case .failed: StateGlyph(shape: .diamond, color: Theme.red, size: 11)
                case .done: StateGlyph(shape: .filled, color: Theme.green, size: 11)
                }
            }
            .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(detail).font(.dsCaption).foregroundStyle(state == .failed ? Tag.red.ink : Theme.ink2).lineLimit(1)
            }
            Spacer(minLength: Space.s)
            if let actionTitle { Button(actionTitle, action: action).buttonStyle(.dsSecondary) }
        }
        .padding(.horizontal, Space.m)
        .frame(height: 40)
    }
}

/// Error banner: message, the error code in mono, the one fix button, dismiss.
struct ErrorBanner: View {
    enum Level { case error, warning, info }
    let message: String
    var code: String? = nil
    var level: Level = .error
    var fixTitle: String? = nil
    var fixImage: String = "terminal"
    var onFix: () -> Void = {}
    var onDismiss: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: Space.sm) {
            StateGlyph(shape: level == .info ? .ringDot : (level == .warning ? .triangle : .diamond),
                       color: level == .info ? Theme.blue : (level == .warning ? Theme.orange : Theme.red), size: 10)
            Text(message).font(.dsBody).foregroundStyle(Theme.ink).lineLimit(2)
            if let code { Text(verbatim: code).font(.dsMonoSmall).foregroundStyle(Theme.ink2).lineLimit(1).truncationMode(.middle).copyable(code) }
            Spacer(minLength: Space.s)
            if let fixTitle {
                Button(action: onFix) { Label(fixTitle, systemImage: fixImage) }.buttonStyle(.dsSecondary)
            }
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.ink2)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.dsPlain)
                .accessibilityLabel("Dismiss")
            }
        }
        .padding(.leading, Space.l).padding(.trailing, Space.sm)
        .frame(minHeight: Metric.filterBar)
        .background(fill)
        .accessibilityElement(children: .contain)
    }

    private var fill: Color {
        switch level {
        case .error: Tag.red.fill
        case .warning: Tag.orange.fill
        case .info: Tag.blue.fill
        }
    }
}

struct EmptyStateView: View {
    let systemImage: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: () -> Void = {}

    var body: some View {
        VStack(spacing: Space.xs) {
            Image(systemName: systemImage).font(.system(size: 22, weight: .light)).foregroundStyle(Theme.ink3)
            Text(title).font(.dsTitle).foregroundStyle(Theme.ink)
            Text(message).font(.dsSmall).foregroundStyle(Theme.ink2).multilineTextAlignment(.center).frame(maxWidth: 300)
            if let actionTitle {
                Button(actionTitle, action: action).buttonStyle(.dsPrimary).padding(.top, Space.xs)
            }
        }
        .padding(.vertical, Space.xxl).padding(.horizontal, 30)
        .frame(maxWidth: .infinity)
    }
}

/// "updated 4 min ago ⟳", or an orange "snapshot 2 days old" when stale.
struct FreshnessLabel: View {
    let prefix: String
    let date: Date?
    var staleAfter: TimeInterval = 24 * 3600
    var onRefresh: (() -> Void)? = nil
    var now = Date()

    var body: some View {
        HStack(spacing: 4) {
            if isStale {
                Label("\(prefix) \(age) old", systemImage: "clock").font(.dsSmall).foregroundStyle(Tag.orange.ink)
            } else {
                Text(date == nil ? "\(prefix) never" : "\(prefix) \(age) ago").font(.dsSmall).foregroundStyle(Theme.ink2)
            }
            if let onRefresh {
                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise").font(.system(size: 11)).foregroundStyle(Theme.ink2)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.dsPlain)
                .accessibilityLabel("Refresh")
            }
        }
        .lineLimit(1)
    }

    private var isStale: Bool { date.map { now.timeIntervalSince($0) > staleAfter } ?? false }

    private var age: String {
        guard let date else { return "" }
        let s = max(0, Int(now.timeIntervalSince(date)))
        if s < 60 { return "\(s) s" }
        if s < 3600 { return "\(s / 60) min" }
        if s < 86400 { return "\(s / 3600) h" }
        let d = s / 86400
        return d == 1 ? "1 day" : "\(d) days"
    }
}

// MARK: - Card / section container

/// Bordered 6 pt container that clips its rows (tables, header stacks).
struct DSCard<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(Theme.page)
            .clipShape(.rect(cornerRadius: Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Theme.sep))
    }
}

// MARK: - Copyable text

extension View {
    /// Branch names, ticket keys, SHAs, paths, error codes: selectable, and right-click › Copy.
    func copyable(_ value: String?) -> some View {
        textSelection(.enabled).copyMenu(value)
    }

    /// Right-click › Copy only, for text inside a clickable row (selection would fight the click).
    func copyMenu(_ value: String?) -> some View {
        contextMenu {
                if let value, !value.isEmpty {
                    Button("Copy “\(value.count > 40 ? String(value.prefix(40)) + "…" : value)”") { copy(value) }
                }
            }
    }
}

// MARK: - Back link

/// "‹ My plate" above a nested page: goes back if that's where you came from, else to the parent page.
struct BackLink: View {
    let title: String
    let parent: String
    @EnvironmentObject private var store: ActionStore

    var body: some View {
        Button {
            if store.backStack.last == parent { store.goBack() } else { store.selectedActionID = parent }
        } label: {
            Label(title, systemImage: "chevron.left").font(.dsSmall).foregroundStyle(Theme.ink2)
        }
        .buttonStyle(.plain)
        .help("Back to \(title)")
    }
}
