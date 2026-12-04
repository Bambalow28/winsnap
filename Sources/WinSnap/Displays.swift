import AppKit

/// Remembers where windows sit for each display setup and puts them back when that setup returns
/// (unplug/replug, docking, wake). A setup is every display's UUID + position + size, so a laptop-only
/// setup and a docked one are remembered separately.
/// ponytail: windows are matched by app + title/order; windows of apps opened after restore stay where they are.
final class DisplayMemory {
    static let shared = DisplayMemory()
    private static let storeKey = "placements"

    static var saved: [String: [SavedWindow]] {
        get { loadWindows(storeKey) }
        set { saveWindows(newValue, storeKey) }
    }

    private var known = DisplayMemory.currentKey()  // the setup our snapshots belong to
    private var settle: Timer?                      // non-nil while displays are still changing
    private var pendingWake = false

    private var enabled: Bool { UserDefaults.standard.bool(forKey: "rememberDisplays") }

    static func currentKey() -> String {
        NSScreen.screens.map { s -> String in
            let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
            let uuid = CGDisplayCreateUUIDFromDisplayID(id).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String } ?? "\(id)"
            let f = s.frame
            return "\(uuid)@\(Int(f.minX)),\(Int(f.minY)),\(Int(f.width))x\(Int(f.height))"
        }.sorted().joined(separator: "|")
    }

    func start() {
        let nc = NotificationCenter.default, ws = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [self] _ in changed(wake: false) }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [self] _ in changed(wake: true) }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [self] _ in changed(wake: true) }
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [self] _ in snapshot() }
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [self] _ in snapshot() }
        changed(wake: true)  // put windows back on launch / login too
    }

    /// Save the current windows under the current setup. Skipped while displays are changing, or when the setup
    /// isn't the one we were tracking: then macOS just shuffled windows and saving would overwrite the good data.
    func snapshot() {
        guard enabled, settle == nil, !NSScreen.screens.isEmpty, Self.currentKey() == known, AXIsProcessTrusted() else { return }
        var all = Self.saved
        let fresh = Layouts.capture(), seen = Set(fresh.map(\.bundleID))
        // Apps with no windows this pass (quit, or busy past the AX timeout) keep their last placements.
        // ponytail: those entries never expire; harmless, restore skips apps without windows.
        let windows = fresh + (all[known] ?? []).filter { !seen.contains($0.bundleID) }
        guard !fresh.isEmpty, all[known] != windows else { return }
        all[known] = windows
        Self.saved = all
    }

    private func changed(wake: Bool) {
        guard enabled else { known = Self.currentKey(); return }
        pendingWake = pendingWake || wake
        settle?.invalidate()
        // Wait for displays to finish reconnecting before moving anything.
        settle = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [self] _ in
            settle = nil
            let key = Self.currentKey()
            if key != known || pendingWake, let saved = Self.saved[key] { Layouts.restore(saved) }
            known = key
            pendingWake = false
        }
    }
}
