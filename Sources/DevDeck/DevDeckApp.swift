import AppKit
import SwiftUI

@main
struct DevDeckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = ActionStore()

    var body: some Scene {
        Window("DevDeck", id: "main") {
            MainView()
                .environmentObject(store)
                .environmentObject(store.hatch)
                .frame(minWidth: 820, minHeight: 480)
                .paletteRoot(decor: true)
                .onAppear { appDelegate.store = store }
        }
        .commands {
            CommandGroup(after: .newItem) {
                Button("Back") { store.goBack() }.keyboardShortcut("[")
                Button("Forward") { store.goForward() }.keyboardShortcut("]")
                Button("Refresh Page") { store.refreshCurrentPage() }.keyboardShortcut("r")
                Button("Reload Actions") { store.reload() }.keyboardShortcut("r", modifiers: [.command, .option])
                Button("Open Actions Folder") { NSWorkspace.shared.open(ActionLoader.actionsDirectory) }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
            }
        }

        Settings { SettingsView().paletteRoot() }

        MenuBarExtra {
            MenuBarPanel().environmentObject(store).paletteRoot()
        } label: {
            Image(systemName: store.anyRunning ? "server.rack" : "server.rack")
                .task { appDelegate.store = store; store.bootstrapOnce(); DeskStore.shared.start(); PlateStore.shared.start() }
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: ActionStore?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let snapshotPath = ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT"]
        if snapshotPath == nil {
            // Needed when run unbundled via `swift run`; harmless inside the .app.
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        } else {
            // Snapshot runs stay in the background: no Dock icon, no focus, and invisible windows
            // (cacheDisplay renders the views whatever the window's alpha).
            NSApp.setActivationPolicy(.accessory)
            for t in stride(from: 0.0, through: 3.0, by: 0.1) {
                DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                    for w in NSApp.windows {
                        w.alphaValue = 0
                        w.ignoresMouseEvents = true
                        if w.isKeyWindow || w.isMainWindow { w.orderBack(nil) }
                    }
                }
            }
        }
        if let path = snapshotPath {
            // DEVDECK_SNAPSHOT_APPEARANCE=light|dark forces the look for the shot.
            switch ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT_APPEARANCE"] {
            case "light": NSApp.appearance = NSAppearance(named: .aqua)
            case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
            default: break
            }
            let delay = Double(ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT_DELAY"] ?? "") ?? 6
            // DEVDECK_SNAPSHOT_SIZE=1440x900 resizes the main window first, to check layouts at a given width.
            if let size = ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT_SIZE"]?.split(separator: "x").compactMap({ Double($0) }), size.count == 2 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    for w in NSApp.windows where w.frame.width > 300 && w.contentView != nil {
                        w.setFrame(NSRect(origin: w.frame.origin, size: NSSize(width: size[0], height: size[1])), display: true)
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { Self.snapshot(to: path) }
        }
    }

    /// Debug: render the app's own windows to PNG (no Screen Recording permission needed).
    /// `open -n --env DEVDECK_SNAPSHOT=/path/shot.png build/DevDeckBuild.app`
    private static func snapshot(to path: String) {
        let windows = NSApp.windows.filter { $0.frame.width > 300 && $0.contentView != nil }
        FileHandle.standardError.write("snapshot: \(NSApp.windows.map { "\($0.title) \(Int($0.frame.width))x\(Int($0.frame.height)) visible=\($0.isVisible)" })\n".data(using: .utf8)!)
        for (i, window) in windows.enumerated() {
            guard let view = window.contentView?.superview ?? window.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            let url = URL(fileURLWithPath: i == 0 ? path : path.replacingOccurrences(of: ".png", with: "-\(i).png"))
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store, store.anyRunning else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Commands are still running"
        alert.informativeText = "Quitting sends SIGTERM to them. Containers already started by docker compose keep running."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        MainActor.assumeIsolated { store.cancelAll() }
        return .terminateNow
    }
}

extension ActionStore {
    private static var bootstrapped = false
    func bootstrapOnce() {
        guard !Self.bootstrapped else { return }
        Self.bootstrapped = true
        bootstrap()
    }
}
