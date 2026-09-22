import AppKit

/// Which snap zone a cursor at `p` is in for a screen frame `f` (Cocoa space), as an action id.
/// Edges snap halves, top edge maximizes, corners are quarters.
func zoneID(_ p: CGPoint, in f: CGRect) -> String? {
    let edge: CGFloat = 4, corner: CGFloat = 60
    let l = p.x <= f.minX + edge, r = p.x >= f.maxX - edge
    let t = p.y >= f.maxY - edge, b = p.y <= f.minY + edge
    let atTop = p.y >= f.maxY - corner, atBottom = p.y <= f.minY + corner
    let atLeft = p.x <= f.minX + corner, atRight = p.x >= f.maxX - corner
    if l || r {
        let side = l ? "Left" : "Right"
        return atTop ? "top" + side : atBottom ? "bottom" + side : side.lowercased() + "Half"
    }
    if t { return atLeft ? "topLeft" : atRight ? "topRight" : "maximize" }
    if b { return atLeft ? "bottomLeft" : atRight ? "bottomRight" : nil }
    return nil
}

/// Translucent accent-coloured rectangle showing where a window will land.
final class Preview {
    private let window: NSWindow = {
        let w = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.level = .floating
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.25).cgColor
        v.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.8).cgColor
        v.layer?.borderWidth = 2
        v.layer?.cornerRadius = 10
        w.contentView = v
        return w
    }()

    func show(_ cocoaRect: CGRect) {
        window.setFrame(cocoaRect.insetBy(dx: 6, dy: 6), display: true)
        window.orderFrontRegardless()
    }

    func hide() { window.orderOut(nil) }
}

/// Drag a window to a screen edge/corner: shows a preview, snaps on release.
/// Only counts as a window drag if the clicked window moved without resizing (so text selection etc. is ignored).
final class DragSnap {
    private var window: AXUIElement?
    private var startFrame: CGRect?
    private var zone: (Action, NSScreen)?
    private let preview = Preview()

    func start() {
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [self] _ in down() }
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [self] _ in drag() }
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [self] _ in up() }
    }

    private func down() {
        window = nil; startFrame = nil; zone = nil
        guard UserDefaults.standard.bool(forKey: "dragSnap"),
              let w = Window.at(NSEvent.mouseLocation), let f = Window.frame(w) else { return }
        window = w; startFrame = f
    }

    private func drag() {
        guard let w = window, let s = startFrame, let now = Window.frame(w),
              now.size == s.size, now.origin != s.origin else { return }
        let p = NSEvent.mouseLocation
        // ponytail: edges of screens that touch a neighbour are unreachable, so they never snap; fine for now.
        if let screen = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(p) }),
           let id = zoneID(p, in: screen.frame) {
            let act = action(id)
            zone = (act, screen)
            preview.show(frame(for: act.kind, cur: .zero, on: screen))
        } else {
            zone = nil
            preview.hide()
        }
    }

    private func up() {
        preview.hide()
        defer { window = nil; startFrame = nil; zone = nil }
        guard let w = window, let (act, screen) = zone else { return }
        apply(act, window: w, screen: screen, prior: startFrame)
    }
}
