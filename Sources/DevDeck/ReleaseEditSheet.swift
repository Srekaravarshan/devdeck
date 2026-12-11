import SwiftUI

/// Add a release by hand (name, merge cutoff, release day), or change the dates of one added in the app.
/// Without Claude's calendar sync this is how a desk gets releases. The id comes from the name the way
/// Claude's sync makes it (`release/07dec2026` → `r-07dec2026`), so the calendar later fills the same record.
struct ReleaseEditSheet: View {
    /// nil: a new release.
    let editing: DeskRelease?
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var desk = DeskStore.shared
    @State private var name = ""
    @State private var nameEdited = false
    @State private var cutoff = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date().addingTimeInterval(4 * 86_400)) ?? Date()
    @State private var releaseDay = Date().addingTimeInterval(7 * 86_400)
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(editing == nil ? "Add Release" : "Edit \(editing?.name ?? editing?.id ?? "")").font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 20).padding(.top, 18)
            Form {
                TextField("Name", text: Binding(get: { name }, set: { name = $0; nameEdited = true }), prompt: Text("release/07dec2026"))
                    .disabled(editing != nil)
                DatePicker("Merge cutoff", selection: $cutoff, displayedComponents: [.date, .hourAndMinute])
                DatePicker("Release day", selection: $releaseDay, displayedComponents: .date)
                    .onChange(of: releaseDay) { if !nameEdited, editing == nil { name = DeskMerge.defaultReleaseName(for: releaseDay) } }
                if editing == nil {
                    Text("Id \(DeskMerge.releaseID(forName: name)). A Claude calendar sync that brings the same release updates this record instead of adding another.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let problem { Text(problem).font(.caption).foregroundStyle(Tag.red.ink) }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(editing == nil ? "Add Release" : "Save") { save() }
                    .keyboardShortcut(.defaultAction).buttonStyle(.dsPrimary)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 20).padding(.bottom, 16)
        }
        .frame(width: 440)
        .onAppear {
            if let r = editing {
                name = r.name ?? r.id
                cutoff = r.cutoffDate ?? cutoff
                releaseDay = r.releaseDate ?? releaseDay
            } else {
                name = DeskMerge.defaultReleaseName(for: releaseDay)
            }
        }
    }

    private func save() {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let n = name.trimmingCharacters(in: .whitespaces)
        if desk.saveRelease(name: n, cutoff: cutoff, releaseDay: f.string(from: releaseDay), editing: editing?.id) {
            dismiss()
        } else {
            problem = desk.error
            desk.load()   // the refusal reason is shown here, not as the page's banner
        }
    }
}
