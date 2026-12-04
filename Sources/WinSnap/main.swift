import AppKit
import SwiftUI

if CommandLine.arguments.contains("--selftest") { selfTest(); exit(0) }

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let drag = DragSnap()
    private let radial = RadialSnap()
    private lazy var settings: NSWindow = {
        let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
        w.title = "WinSnap Settings"
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        return w
    }()

    func applicationDidFinishLaunching(_ note: Notification) {
        UserDefaults.standard.register(defaults: ["dragSnap": true, "rememberDisplays": true, "orientation": "auto", "hideMenuIcon": false])
        // Prompts the first time; the grant is what lets us move other apps' windows.
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        // A beachballing app otherwise blocks every AX call (and so our main thread) for ~6s; set on the
        // system-wide element, this timeout applies to all elements.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)
        item.button?.image = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: "WinSnap")
        syncMenuIcon()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.syncMenuIcon()
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        registerHotKeys()
        drag.start()
        radial.start()
        DisplayMemory.shared.start()
    }

    // Rebuilt on every open so saved layouts and shortcuts are always current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for (i, a) in actions.enumerated() {
            let mi = NSMenuItem(title: a.title, action: #selector(run(_:)), keyEquivalent: "")
            mi.tag = i
            mi.target = self
            mi.toolTip = Bindings.shared.map[a.id]?.display
            menu.addItem(mi)
        }
        menu.addItem(.separator())

        let layouts = Layouts.all.keys.sorted()
        let sub = NSMenu()
        sub.addItem(item("Save Current Layout…", #selector(saveLayout)))
        if !layouts.isEmpty { sub.addItem(.separator()) }
        for name in layouts { sub.addItem(item(name, #selector(restoreLayout(_:)), name)) }
        if !layouts.isEmpty {
            sub.addItem(.separator())
            let del = NSMenu()
            for name in layouts { del.addItem(item(name, #selector(deleteLayout(_:)), name)) }
            let delItem = NSMenuItem(title: "Delete", action: nil, keyEquivalent: "")
            delItem.submenu = del
            sub.addItem(delItem)
        }
        let layoutsItem = NSMenuItem(title: "Layouts", action: nil, keyEquivalent: "")
        layoutsItem.submenu = sub
        menu.addItem(layoutsItem)

        menu.addItem(item("Settings…", #selector(openSettings), nil, ","))
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func item(_ title: String, _ sel: Selector, _ name: String? = nil, _ key: String = "") -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        mi.target = self
        mi.representedObject = name
        return mi
    }

    @objc private func run(_ sender: NSMenuItem) { apply(actions[sender.tag]) }

    @objc private func restoreLayout(_ sender: NSMenuItem) {
        if let name = sender.representedObject as? String, let l = Layouts.all[name] { Layouts.restore(l) }
    }

    @objc private func deleteLayout(_ sender: NSMenuItem) {
        if let name = sender.representedObject as? String { Layouts.all[name] = nil }
    }

    @objc private func saveLayout() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Save current window layout"
        alert.informativeText = "Name it; saving an existing name overwrites it."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else { return }
        Layouts.all[field.stringValue] = Layouts.capture()
    }

    // Setting isVisible re-triggers UserDefaults.didChangeNotification even when unchanged,
    // which would call this again — guard so the loop stops instead of overflowing the stack.
    private func syncMenuIcon() {
        let visible = !UserDefaults.standard.bool(forKey: "hideMenuIcon")
        if item.isVisible != visible { item.isVisible = visible }
    }

    // Opening the app while it's running (Finder, Spotlight) shows Settings: the way back when the icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return false
    }

    @objc private func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        settings.center()
        settings.makeKeyAndOrderFront(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
