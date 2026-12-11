import AppKit

/// Navigation for pages that must not observe `ActionStore`: the store publishes on every service
/// status probe, and a page that observes it redraws its whole table each time, which jumps the
/// scroll position and closes popovers or takes focus from them. Use it as `private let store = Nav()`.
@MainActor
struct Nav {
    var selectedActionID: String? {
        get { ActionStore.current?.selectedActionID }
        nonmutating set { ActionStore.current?.selectedActionID = newValue }
    }
    var checkoutPaths: [String] { ActionStore.current?.checkoutPaths ?? [] }
}

/// True while a text field or text view has keyboard focus (in any window, popovers included).
/// Single-letter page shortcuts check this so typing "d" in a search or the Marks picker stays text.
@MainActor
func isTypingInTextField() -> Bool {
    NSApp.keyWindow?.firstResponder is NSText || NSApp.keyWindow?.firstResponder is NSTextView
}
