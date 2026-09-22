import AppKit

struct SavedWindow: Codable {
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
        var used = Set<CFHashCode>()
        for s in saved {
            guard NSScreen.screens.contains(where: { $0.frame.intersects(flip(s.frame)) }),
                  let app = NSRunningApplication.runningApplications(withBundleIdentifier: s.bundleID).first else { continue }
            // Match by title first (tab-less apps), else take the next unclaimed window in AX order.
            let free = Window.windows(of: app.processIdentifier).filter { !used.contains(CFHash($0)) }
            guard let w = free.first(where: { Window.title($0) == s.title }) ?? free.first else { continue }
            used.insert(CFHash(w))
            Window.set(w, s.frame)
        }
    }
}
