import AppKit
import SwiftUI

/// DevDeck › Settings (⌘,).
struct SettingsView: View {
    @ObservedObject private var plate = PlateStore.shared
    @ObservedObject private var notifier = Notifier.shared
    @AppStorage("jiraBase") private var jiraBase = ""
    @AppStorage(releaseChannelKey) private var releaseChannel = ""

    var body: some View {
        Form {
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
