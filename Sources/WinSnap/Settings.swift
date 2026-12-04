import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var mods: UInt32    // Carbon modifier flags
    var label: String   // key glyph, captured at record time

    var display: String {
        [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
            .filter { mods & UInt32($0.0) != 0 }.map(\.1).joined() + label
    }
}

/// Action id → shortcut, persisted. A missing id means unbound.
final class Bindings: ObservableObject {
    static let shared = Bindings()
    private static let key = "shortcuts"
    static var defaults: [String: Shortcut] { Dictionary(uniqueKeysWithValues: actions.map { ($0.id, $0.shortcut) }) }

    @Published private(set) var map: [String: Shortcut] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(map), forKey: Self.key) }
    }

    private init() {
        map = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([String: Shortcut].self, from: $0) } ?? Self.defaults
    }

    func set(_ id: String, _ s: Shortcut?) {
        var m = map
        if let s { m = m.filter { $0.value != s } }  // a combo can only drive one action: steal it
        m[id] = s
        map = m
    }

    func reset() { map = Self.defaults }
}

private let keyNames: [UInt16: String] = [123: "←", 124: "→", 125: "↓", 126: "↑", 36: "↩", 76: "↩", 51: "⌫", 48: "⇥", 49: "Space"]

private struct Recorder: View {
    let action: Action
    @ObservedObject private var bindings = Bindings.shared
    @State private var monitor: Any?

    var body: some View {
        Button(monitor != nil ? "Press keys…" : bindings.map[action.id]?.display ?? "None") {
            monitor == nil ? start() : stop()
        }
        .frame(minWidth: 110)
        .onDisappear { if monitor != nil { stop() } }
    }

    // Carbon swallows registered combos before AppKit sees them, so unbind everything while recording.
    private func start() {
        unregisterHotKeys()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            handle(e)
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        registerHotKeys()
    }

    private func handle(_ e: NSEvent) {
        let f = e.modifierFlags
        var m: UInt32 = 0
        if f.contains(.control) { m |= UInt32(controlKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        if f.contains(.command) { m |= UInt32(cmdKey) }
        switch e.keyCode {
        case 53: break                                    // esc cancels
        case 51 where m == 0: bindings.set(action.id, nil) // delete clears
        default:
            // Require ctrl/opt/cmd so a plain letter can't be hijacked system-wide.
            guard m & UInt32(controlKey | optionKey | cmdKey) != 0 else { return NSSound.beep() }
            let label = keyNames[e.keyCode] ?? e.charactersIgnoringModifiers?.uppercased() ?? "?"
            bindings.set(action.id, Shortcut(keyCode: UInt32(e.keyCode), mods: m, label: label))
        }
        stop()
    }
}

struct SettingsView: View {
    @ObservedObject private var bindings = Bindings.shared
    @AppStorage("dragSnap") private var dragSnap = true
    @AppStorage("hideMenuIcon") private var hideMenuIcon = false
    @AppStorage("radialTrigger") private var radialTrigger = "ctrlCmd"
    @AppStorage("orientation") private var orientation = "auto"
    @AppStorage("rememberDisplays") private var rememberDisplays = true
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var setups = DisplayMemory.saved.count

    var body: some View {
        Form {
            Section("Shortcuts") {
                ForEach(actions, id: \.id) { a in
                    HStack { Text(a.title); Spacer(); Recorder(action: a) }
                }
                Button("Reset to Defaults") { bindings.reset(); registerHotKeys() }
            }
            Section("General") {
                Toggle("Snap windows dragged to screen edges", isOn: $dragSnap)
                Picker("Radial snap: hold", selection: $radialTrigger) {
                    ForEach(radialTriggers, id: \.id) { Text($0.name).tag($0.id) }
                }
                Picker("Thirds & radial layout", selection: $orientation) {
                    Text("Auto (by screen shape)").tag("auto")
                    Text("Horizontal (left / middle / right)").tag("horizontal")
                    Text("Vertical (top / middle / bottom)").tag("vertical")
                }
                Toggle("Hide menu bar icon", isOn: $hideMenuIcon)
                if hideMenuIcon {
                    Text("To get back here, open WinSnap again from Applications or Spotlight.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Launch at login", isOn: $login)
                    .onChange(of: login) { on in
                        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                        loginStatus = SMAppService.mainApp.status
                    }
                if login && loginStatus != .enabled {
                    Text("Not active yet: approve WinSnap in System Settings → General → Login Items, and run it from /Applications.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Displays") {
                Toggle("Remember window positions per display setup", isOn: $rememberDisplays)
                Button("Forget saved display setups (\(setups))") {
                    DisplayMemory.saved = [:]
                    setups = 0
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 720)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            setups = DisplayMemory.saved.count
        }
    }
}
