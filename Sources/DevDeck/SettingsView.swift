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
            ConnectionsSettingsSection()
            Section("Appearance") {
                LabeledContent("Theme") { Text((Palette(rawValue: palette) ?? .standard).title) }
                ThemeGrid(selection: $palette)
                Picker("Mode", selection: $mode) {
                    ForEach(AppearanceMode.allCases) { m in Text(m.title).tag(m.rawValue) }
                }
                .pickerStyle(.segmented)
                Text("Every theme has a light and a dark version; Mode picks which.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Theme art") {
                ThemeArtPicker()
                Text("For the theme above: a background photo, blurred behind the window, and a character at the bottom of the sidebar. Use either or both. Files live in ~/.config/devdeck/theme-art, named after the theme.")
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
            FlockSettingsSection()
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

/// Theme cards: a strip of the theme's colours and its name; click to switch.
private struct ThemeGrid: View {
    @Binding var selection: String

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
            ForEach(Palette.allCases) { p in card(p) }
        }
        .padding(.vertical, 2)
    }

    private func card(_ p: Palette) -> some View {
        let on = p.rawValue == selection
        return Button { selection = p.rawValue } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 0) {
                    ForEach(Array(p.chips.enumerated()), id: \.offset) { _, hex in
                        Rectangle().fill(Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                                               blue: Double(hex & 0xFF) / 255))
                    }
                }
                .frame(height: 22)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.black.opacity(0.1)))
                HStack(spacing: 4) {
                    Text(p.title).font(.system(size: 12, weight: on ? .semibold : .regular))
                    if ArtKind.allCases.contains(where: { ThemeArt.file(for: p, $0) != nil }) {
                        Image(systemName: "photo").font(.system(size: 10)).foregroundStyle(Theme.ink3).help("Has theme art")
                    }
                    Spacer(minLength: 0)
                    if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent) }
                }
            }
            .padding(6)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.accentBg : .clear))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Theme.accent : Theme.sep, lineWidth: on ? 1.5 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(p.title) theme")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
