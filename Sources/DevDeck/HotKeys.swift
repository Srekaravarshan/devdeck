import AppKit
import Carbon.HIToolbox

/// System-wide shortcuts via Carbon RegisterEventHotKey: works while the app is in the background,
/// needs no Accessibility permission. Shortcut strings look like "ctrl+opt+cmd+s".
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private var refs: [EventHotKeyRef] = []
    private var handlers: [UInt32: () -> Void] = [:]
    private var installed = false
    private(set) var failures: [String] = []

    func rebind(actions: [ActionDef], perform: @escaping (_ actionID: String, _ commandID: String) -> Void) {
        installIfNeeded()
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        handlers = [:]
        failures = []
        var nextID: UInt32 = 1
        for action in actions {
            for command in action.manifest.commands {
                guard let spec = command.shortcut else { continue }
                guard let (keyCode, modifiers) = Self.parse(spec) else {
                    failures.append("\(action.id)/\(command.id): can't parse \"\(spec)\"")
                    continue
                }
                var ref: EventHotKeyRef?
                let hotKeyID = EventHotKeyID(signature: OSType(0x44564B44) /* DVKD */, id: nextID)
                let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
                if status == noErr, let ref {
                    refs.append(ref)
                    let (a, c) = (action.id, command.id)
                    handlers[nextID] = { perform(a, c) }
                    nextID += 1
                } else {
                    failures.append("\(action.id)/\(command.id): \"\(spec)\" is taken (\(status))")
                }
            }
        }
    }

    fileprivate func fire(_ id: UInt32) {
        DispatchQueue.main.async { self.handlers[id]?() }
    }

    private func installIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            HotKeyCenter.shared.fire(hotKeyID.id)
            return noErr
        }, 1, &spec, nil, nil)
    }

    static func parse(_ spec: String) -> (UInt32, UInt32)? {
        var modifiers: UInt32 = 0
        var key: UInt32?
        for token in spec.lowercased().split(separator: "+").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            switch token {
            case "cmd", "command", "⌘": modifiers |= UInt32(cmdKey)
            case "opt", "option", "alt", "⌥": modifiers |= UInt32(optionKey)
            case "ctrl", "control", "⌃": modifiers |= UInt32(controlKey)
            case "shift", "⇧": modifiers |= UInt32(shiftKey)
            default:
                guard key == nil, let code = keyCodes[token] else { return nil }
                key = code
            }
        }
        guard let key, modifiers != 0 else { return nil }
        return (key, modifiers)
    }

    /// Human-readable form for the UI, e.g. "⌃⌥⌘S".
    static func display(_ spec: String) -> String {
        var out = ""
        let tokens = spec.lowercased().split(separator: "+").map { String($0) }
        if tokens.contains(where: { ["ctrl", "control"].contains($0) }) { out += "⌃" }
        if tokens.contains(where: { ["opt", "option", "alt"].contains($0) }) { out += "⌥" }
        if tokens.contains("shift") { out += "⇧" }
        if tokens.contains(where: { ["cmd", "command"].contains($0) }) { out += "⌘" }
        let key = tokens.last { !["ctrl", "control", "opt", "option", "alt", "shift", "cmd", "command"].contains($0) } ?? ""
        return out + key.uppercased()
    }

    private static let keyCodes: [String: UInt32] = {
        var map: [String: UInt32] = [
            "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E, "f": kVK_ANSI_F,
            "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L,
            "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O, "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R,
            "s": kVK_ANSI_S, "t": kVK_ANSI_T, "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X,
            "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
            "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
            "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
            "space": kVK_Space, "return": kVK_Return, "enter": kVK_Return, "escape": kVK_Escape, "esc": kVK_Escape,
            "tab": kVK_Tab, "up": kVK_UpArrow, "down": kVK_DownArrow, "left": kVK_LeftArrow, "right": kVK_RightArrow,
            "-": kVK_ANSI_Minus, "=": kVK_ANSI_Equal, ",": kVK_ANSI_Comma, ".": kVK_ANSI_Period, "/": kVK_ANSI_Slash,
            ";": kVK_ANSI_Semicolon, "'": kVK_ANSI_Quote, "[": kVK_ANSI_LeftBracket, "]": kVK_ANSI_RightBracket,
            "`": kVK_ANSI_Grave, "\\": kVK_ANSI_Backslash,
        ].mapValues { UInt32($0) }
        let fKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                     kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19]
        for (i, code) in fKeys.enumerated() { map["f\(i + 1)"] = UInt32(code) }
        return map
    }()
}
