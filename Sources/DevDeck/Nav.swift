import Foundation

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
