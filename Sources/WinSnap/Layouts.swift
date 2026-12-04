import AppKit

struct SavedWindow: Codable, Equatable {
    let bundleID: String
    let title: String
    let frame: CGRect   // AX space
}

func loadWindows(_ key: String) -> [String: [SavedWindow]] {
    UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([String: [SavedWindow]].self, from: $0) } ?? [:]
}

func saveWindows(_ v: [String: [SavedWindow]], _ key: String) {
    UserDefaults.standard.set(try? JSONEncoder().encode(v), forKey: key)
}

/// Named snapshots of every visible window's frame, persisted in UserDefaults.
/// ponytail: absolute frames, so a different monitor setup lands windows wrong; also never launches missing apps.
enum Layouts {
    private static let key = "layouts"

    static var all: [String: [SavedWindow]] {
        get { loadWindows(key) }
        set { saveWindows(newValue, key) }
    }

    static func capture() -> [SavedWindow] {
        var out: [SavedWindow] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier else { continue }
            for w in Window.windows(of: app.processIdentifier) {
                if let f = Window.frame(w) { out.append(SavedWindow(bundleID: id, title: Window.title(w), frame: f)) }
            }
        }
        return out
    }

    static func restore(_ saved: [SavedWindow]) {
        let onScreen = saved.filter { s in NSScreen.screens.contains { $0.frame.intersects(flip(s.frame)) } }
        // Unplaced windows per app, read once: (window, title).
        var free: [String: [(AXUIElement, String)]] = [:]
        for id in Set(onScreen.map(\.bundleID)) {
            free[id] = NSRunningApplication.runningApplications(withBundleIdentifier: id)
                .flatMap { Window.windows(of: $0.processIdentifier) }.map { ($0, Window.title($0)) }
        }
        // Exact title matches go first, so a saved window whose title changed can't steal another's match;
        // the rest take the remaining windows in AX order.
        var rest: [SavedWindow] = []
        for s in onScreen {
            if let i = free[s.bundleID]?.firstIndex(where: { $0.1 == s.title }) {
                Window.set(free[s.bundleID]!.remove(at: i).0, s.frame)
            } else { rest.append(s) }
        }
        for s in rest where free[s.bundleID]?.isEmpty == false {
            Window.set(free[s.bundleID]!.removeFirst().0, s.frame)
        }
    }
}
