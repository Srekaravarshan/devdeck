import AppKit
import SwiftUI

/// DevDeck › Settings (⌘,).
struct SettingsView: View {
    @ObservedObject private var plate = PlateStore.shared
    @ObservedObject private var notifier = Notifier.shared
    @AppStorage("jiraBase") private var jiraBase = ""
    @AppStorage(releaseChannelKey) private var releaseChannel = ""
    @AppStorage(Palette.key) private var palette = Palette.standard.rawValue
    @AppStorage(AppearanceMode.key) private var mode = AppearanceMode.system.rawValue

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Colours", selection: $palette) {
                    ForEach(Palette.allCases) { p in Text(p.title).tag(p.rawValue) }
                }
                .pickerStyle(.segmented)
                PaletteSwatches(palette: Palette(rawValue: palette) ?? .standard)
                Picker("Mode", selection: $mode) {
                    ForEach(AppearanceMode.allCases) { m in Text(m.title).tag(m.rawValue) }
                }
                .pickerStyle(.segmented)
                Text("Dusk takes its colours from the app icon: cream paper, forest-green accents, a peach and rose sky.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Plate") {
                Stepper("Usual items per release: \(plate.capacity)", value: Binding(get: { plate.capacity }, set: { plate.setCapacity($0) }), in: 1...30)
                LabeledContent("Plate file") {
                    Button((PlateStore.fileURL.path as NSString).abbreviatingWithTildeInPath) {
                        NSWorkspace.shared.activateFileViewerSelecting([PlateStore.fileURL])
                    }
                    .buttonStyle(.link)
                }
                LabeledContent("Desk snapshot") {
                    Button((DeskStore.fileURL.path as NSString).abbreviatingWithTildeInPath) {
                        NSWorkspace.shared.activateFileViewerSelecting([DeskStore.fileURL])
                    }
                    .buttonStyle(.link)
                }
            }
            DeskSyncSettingsSection()
            Section("Notifications") {
                Toggle("Jobs finished or failed", isOn: notifier.$jobs)
                Toggle("Cutoff in 3 h with plate items not merged yet", isOn: notifier.$cutoff)
            }
            Section("Links") {
                TextField("Jira base URL", text: $jiraBase, prompt: Text("https://your-site.atlassian.net"))
                Text("Used for “Open in Jira” when the snapshot has no link for a ticket.").font(.caption).foregroundStyle(.secondary)
                TextField("Release PRs channel", text: $releaseChannel, prompt: Text("https://your-team.slack.com/archives/…"))
                Text("Slack channel link for “Open channel” in the Announce sheet. Hidden when empty.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Actions") {
                LabeledContent("Actions folder") {
                    Button((ActionLoader.actionsDirectory.path as NSString).abbreviatingWithTildeInPath) { NSWorkspace.shared.open(ActionLoader.actionsDirectory) }
                        .buttonStyle(.link)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 640)
    }
}

/// A row of colour chips previewing a palette (fixed hex, so it shows the palette you're about to pick).
private struct PaletteSwatches: View {
    let palette: Palette
    private var chips: [UInt32] {
        palette == .dusk
            ? [0xFFFBF6, 0xF7C59F, 0xEFA48B, 0xC98E95, 0x7E8C7A, 0x4E7A66, 0x8FA6A3, 0x2F3A33]
            : [0xFFFFFF, 0xF7F7F5, 0xEFEFED, 0x2383E2, 0x4F9768, 0xD9730D, 0xE03E3E, 0x37352F]
    }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(chips, id: \.self) { hex in
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255))
                    .frame(width: 26, height: 18)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.black.opacity(0.1)))
            }
        }
    }
}
