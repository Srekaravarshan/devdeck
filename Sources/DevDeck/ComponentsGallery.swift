import SwiftUI

/// Hidden page that shows every v2 component, mirroring the design's component sheet.
/// Reach it with `DEVDECK_SNAPSHOT_SELECT=debug:components` (no sidebar entry).
enum DebugNav {
    static let components = "debug:components"
}

struct ComponentsGallery: View {
    @State private var quickWins = true
    @State private var urgent = false
    @State private var group = "area"
    @State private var sort = "easiest"
    private let now = Date()
    /// Snapshot aid: DEVDECK_GALLERY_SKIP=n hides the first n sections so later ones fit in one shot.
    private let skip = Int(ProcessInfo.processInfo.environment["DEVDECK_GALLERY_SKIP"] ?? "") ?? 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Component sheet").font(.dsDocTitle).foregroundStyle(Theme.ink)
                    Text("One status vocabulary everywhere: shape + colour + word.").font(.dsBody).foregroundStyle(Theme.ink2)
                }
                VStack(alignment: .leading, spacing: Space.l) {
                    if skip <= 0 { section("Service status", "Badge = glyph + word in a tinted 4 pt tag") { serviceStatus } }
                    if skip <= 1 { section("Pipeline stage") { pipeline } }
                    if skip <= 2 { section("Pills & tags", "Jira · priority bars · test effort meter · fix state · PR chip · repo · plate stage") { pills } }
                    if skip <= 3 { section("Filter bar") { filterBar } }
                    if skip <= 4 { section("Release header") { releaseHeaders } }
                    if skip <= 5 { section("Kanban card", "Next step is the one button") { kanban } }
                    if skip <= 6 { section("Confirm sheet", "Confirm stays disabled until the dry run passes for these inputs") { confirm } }
                    if skip <= 7 { section("Job tile · error banner · empty state · freshness") { jobsAndStates } }
                    if skip <= 8 { section("Buttons") { buttons } }
                }
            }
            .padding(Space.xxxl)
            .frame(maxWidth: 960, alignment: .leading)
        }
        .background(Theme.side)
        .navigationTitle("Components")
    }

    private func section<C: View>(_ title: String, _ sub: String? = nil, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.dsSection).foregroundStyle(Theme.ink)
            if let sub { Text(sub).font(.dsSmall).foregroundStyle(Theme.ink2).padding(.top, 2) }
            content().padding(.top, Space.m)
        }
        .padding(.horizontal, Space.xl).padding(.top, 18).padding(.bottom, Space.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.page, in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.sep))
    }

    private var serviceStatus: some View {
        FlowRow {
            StatusBadge(kind: .running, title: "Running")
            StatusBadge(kind: .stopped, title: "Stopped")
            StatusBadge(kind: .partial, title: "Needs attention")
            StatusBadge(kind: .error, title: "Error")
            StatusBadge(kind: .elsewhere, title: "worktree2")
            StatusBadge(kind: .unknown, title: "Checking…")
            StatusBadge(kind: .stopped, title: "Starting…", working: true)
            StatusBadge(kind: .running, title: "Stopping…", working: true)
        }
    }

    private var pipeline: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            FlowRow {
                ForEach([StepState.done, .current, .blocked, .failed, .notYet, .notApplicable], id: \.word) { s in
                    HStack(spacing: 6) {
                        StateGlyph(shape: s.shape, color: s.color, size: 10)
                        Text(s.word.prefix(1).uppercased() + s.word.dropFirst()).font(.dsSmall).foregroundStyle(Theme.ink)
                    }
                }
            }
            PipelineStrip(states: [.branch: .done, .pr: .done, .review: .current, .staging: .notApplicable])
            // The 10-step ticket timeline: compact (tables) and full (ticket page).
            let sample = HatchPipeline(sample: [.done, .done, .done, .done, .skipped, .done, .done, .current, .todo, .todo],
                                       details: ["Pushed", "#5843 merged", "Passed", "sse-squad-core/plate · b27dda7", "Not deployed (optional)",
                                                 "#5950 open → release/07dec2026", "Posted 11 Dec", "Not started", "", "Ships 17 Dec"])
            PipelineView(pipeline: sample).frame(width: PipelineView.width)
            PipelineTimeline(pipeline: sample)
        }
    }

    private var pills: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            FlowRow { ForEach(["To Do", "In Progress", "In Review", "Ready for Release", "Reopened"], id: \.self) { JiraPill(status: $0) } }
            FlowRow { ForEach(["Urgent", "High", "Medium", "Low"], id: \.self) { PriorityMark(priority: $0, showLabel: true) } }
            FlowRow { ForEach(Effort.allCases, id: \.self) { EffortMeter(effort: $0) } }
            FlowRow { ForEach(FixState.allCases, id: \.self) { FixStatePill(state: $0) } }
            FlowRow {
                PRPill(repo: "app-v1", number: 5471, state: .merged)
                PRPill(repo: "app-v1", number: 5390, state: .open)
                PRPill(repo: "survey-ui", number: 577, state: .failing)
                PRPill(repo: "app-v1", number: 5502, state: .draft)
                RepoPill(repo: "app-v1")
                RepoPill(repo: "survey-ui")
                PlateStagePill(stage: .fixing)
                PlateStagePill(stage: .blocked)
            }
        }
    }

    private var filterBar: some View {
        DSCard {
            FilterBarShell {
                Button {} label: { Label("Filter", systemImage: "line.3.horizontal.decrease").fixedSize() }.buttonStyle(.dsPlain).foregroundStyle(Theme.ink2)
                FilterChip(field: "Effort", value: "Easy, Medium") {}
                ToggleChip(title: "Quick wins", isOn: $quickWins)
                ToggleChip(title: "Urgent", isOn: $urgent)
            } trailing: {
                ValueMenu(title: "Group", options: [("area", "Area"), ("release", "Release"), ("none", "None")], selection: $group)
                ValueMenu(title: "Sort", options: [("easiest", "Easiest first"), ("oldest", "Oldest first"), ("priority", "Priority")], selection: $sort)
            }
            HStack(spacing: Space.m) {
                PriorityMark(priority: "Medium")
                Text(verbatim: "SSE-60742").font(.dsMono).foregroundStyle(Theme.ink).frame(width: 76, alignment: .leading)
                Text("Submit stays disabled for a non-required Slider").font(.dsBody).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 0)
                EffortMeter(effort: .E)
                FixStatePill(state: .prOpen)
            }
            .padding(.horizontal, Space.l).frame(height: Metric.rowDense)
        }
    }

    private var releaseHeaders: some View {
        DSCard {
            ReleaseHeader(name: "release/14dec2026", cutoff: now.addingTimeInterval(2 * 86400 + 3600), ships: now.addingTimeInterval(8 * 86400), itemCount: 4, now: now)
            ReleaseHeader(name: "release/03dec2026", cutoff: now.addingTimeInterval(9 * 3600 + 120), ships: nil, itemCount: 2,
                          note: "under 24 h turns orange", now: now)
        }
    }

    private var kanban: some View {
        HStack(alignment: .top, spacing: Space.m) {
            KanbanCard(key: "SSE-65318", title: "Deleted Matrix statement should show as deleted in Display Logic",
                       effort: .E, nextStep: "Open PR", age: "2 d", worktree: "main").frame(width: 190)
            KanbanCard(key: "SSE-67105", title: "Logic jump skips the last page on mobile",
                       effort: .M, blocker: "Product decision · 3 d", age: "11 d").frame(width: 190)
        }
    }

    private var confirm: some View {
        ZStack(alignment: .top) {
            Theme.scrim
            ConfirmSheet(systemImage: "arrow.triangle.merge", title: "Merge SSE-65318 into the squad line?", summary: "Every gate passes.",
                         dryRunState: .done,
                         gates: [GateItem(ok: .done, name: "Gate table", detail: "6 of 6"), GateItem(ok: .done, name: "Merge", detail: "no conflicts")],
                         command: "hatch squad-merge sse-squad-distribution/dec-w2 --tickets SSE-65318",
                         confirmTitle: "Merge", onCancel: {}, onConfirm: {})
                .clipShape(.rect(cornerRadius: Radius.sheet))
                .overlay(RoundedRectangle(cornerRadius: Radius.sheet).strokeBorder(Theme.sep2))
                .shadow(color: .black.opacity(0.25), radius: 20, y: 8)
                .scaleEffect(0.8, anchor: .top)
                .padding(.top, 24)
        }
        .frame(height: 360)
        .background(Theme.group)
        .clipShape(.rect(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Theme.sep))
    }

    private var jobsAndStates: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            DSCard {
                JobTile(title: "Deploy → sq-07", detail: "Push images · 3:12", actionTitle: "Stop waiting")
                Divider()
                JobTile(title: "Migrate · app-v1 server", detail: "Failed · exit 1", state: .failed, actionTitle: "Retry")
            }
            DSCard {
                ErrorBanner(message: "GitHub sign-in expired.", code: "github_auth_required", fixTitle: "Run login in Terminal", onDismiss: {})
            }
            DSCard {
                EmptyStateView(systemImage: "tray", title: "Nothing on your plate", message: "Pick bugs from the pool to plan your release.",
                               actionTitle: "Open bug pool")
            }
            FlowRow {
                FreshnessLabel(prefix: "updated", date: now.addingTimeInterval(-240), onRefresh: {}, now: now)
                FreshnessLabel(prefix: "snapshot", date: now.addingTimeInterval(-2 * 86400 - 60), now: now)
            }
        }
    }

    private var buttons: some View {
        FlowRow {
            Button("Start working") {}.buttonStyle(.dsPrimary)
            Button("Retry") {}.buttonStyle(.dsSecondary)
            Button("Show them") {}.buttonStyle(.dsPlain)
            Button("Disabled") {}.buttonStyle(.dsPrimary).disabled(true)
            Button("Merge") {}.buttonStyle(DSButtonStyle(kind: .primary, large: true))
            Button("Release-merge") {}.buttonStyle(DSButtonStyle(kind: .destructive, large: true))
        }
    }
}

/// Simple wrapping row (8 pt gaps), for pills and tags.
struct FlowRow: Layout {
    var spacing: CGFloat = Space.s

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineH: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += lineH + spacing; lineH = 0 }
            x += s.width + spacing
            maxX = max(maxX, x - spacing)
            lineH = max(lineH, s.height)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + lineH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX { x = bounds.minX; y += lineH + spacing; lineH = 0 }
            v.place(at: CGPoint(x: x, y: y + (lineH > 0 ? 0 : 0)), anchor: .topLeading, proposal: .unspecified)
            x += s.width + spacing
            lineH = max(lineH, s.height)
        }
    }
}
