import AppKit

struct RadialTrigger {
    let id: String
    let name: String
    let flags: NSEvent.ModifierFlags?
}

let radialTriggers = [
    RadialTrigger(id: "ctrlCmd", name: "⌃ ⌘", flags: [.control, .command]),
    RadialTrigger(id: "ctrlFn", name: "⌃ fn", flags: [.control, .function]),
    RadialTrigger(id: "optFn", name: "⌥ fn", flags: [.option, .function]),
    RadialTrigger(id: "off", name: "Off", flags: nil),
]

// Sector 0 = east, then counter-clockwise in 45° steps (E, NE, N, NW, W, SW, S, SE).
// Inner ring = halves and quarters; outer ring = thirds and extras, arranged along the screen's long axis.
// Edit the ids to remap.
private let innerRing = ["rightHalf", "topRight", "topHalf", "topLeft", "leftHalf", "bottomLeft", "bottomHalf", "bottomRight"]
private let landscapeOuter = ["lastThird", "lastTwoThirds", "maximize", "firstTwoThirds", "firstThird", "restore", "centerThird", "nextDisplay"]
private let portraitOuter = ["centerThird", "firstTwoThirds", "firstThird", "restore", "maximize", "nextDisplay", "lastThird", "lastTwoThirds"]

func rings(portrait: Bool) -> [[String]] { [innerRing, portrait ? portraitOuter : landscapeOuter] }

private let dead: CGFloat = 22, split: CGFloat = 70, outer: CGFloat = 110

/// Action id under an offset (y up) from the dot; nil inside the dead zone, which means "cancel".
func radialPick(dx: CGFloat, dy: CGFloat, portrait: Bool) -> String? {
    let r = hypot(dx, dy)
    guard r >= dead else { return nil }
    var deg = atan2(dy, dx) * 180 / .pi + 22.5
    if deg < 0 { deg += 360 }
    return rings(portrait: portrait)[r < split ? 0 : 1][Int(deg / 45) % 8]
}

private func text(_ t: String, size: CGFloat, weight: NSFont.Weight = .regular, at p: CGPoint) {
    let s = NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: NSColor.white])
    s.draw(at: CGPoint(x: p.x - s.size().width / 2, y: p.y - s.size().height / 2))
}

final class RadialView: NSView {
    var selected: String? { didSet { needsDisplay = true } }
    var portrait = false { didSet { needsDisplay = true } }

    override func draw(_ dirty: NSRect) {
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        for (ring, ids) in rings(portrait: portrait).enumerated() {
            let (r0, r1) = ring == 0 ? (dead, split) : (split, outer)
            for (i, id) in ids.enumerated() {
                let a0 = CGFloat(i) * 45 - 22.5
                let path = NSBezierPath()
                path.appendArc(withCenter: c, radius: r1 - 1, startAngle: a0 + 1, endAngle: a0 + 44)
                path.appendArc(withCenter: c, radius: r0 + 1, startAngle: a0 + 44, endAngle: a0 + 1, clockwise: true)
                path.close()
                (id == selected ? NSColor.controlAccentColor : NSColor.black.withAlphaComponent(0.6)).setFill()
                path.fill()
                let mid = (a0 + 22.5) * .pi / 180, r = (r0 + r1) / 2
                glyph(id, at: CGPoint(x: c.x + r * cos(mid), y: c.y + r * sin(mid)))
            }
        }
        NSColor.white.setFill()
        NSBezierPath(ovalIn: CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10)).fill()

        if let selected {
            let title = action(selected).title
            let size = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)]).size()
            let p = CGPoint(x: c.x, y: c.y - outer - 18)
            NSColor.black.withAlphaComponent(0.7).setFill()
            NSBezierPath(roundedRect: CGRect(x: p.x - size.width / 2 - 9, y: p.y - size.height / 2 - 3, width: size.width + 18, height: size.height + 6),
                         xRadius: 9, yRadius: 9).fill()
            text(title, size: 13, weight: .semibold, at: p)
        }
    }

    /// Mini screen with the target region filled, or a symbol for actions that aren't a region.
    private func glyph(_ id: String, at p: CGPoint) {
        let kind = action(id).kind
        var u = region(kind, portrait: portrait)
        switch kind {
        case .center: u = CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4)
        case .restore: return text("↺", size: 17, at: p)
        case .display: return text("⇢", size: 17, at: p)
        default: break
        }
        let box = portrait ? CGRect(x: p.x - 7, y: p.y - 11, width: 14, height: 22) : CGRect(x: p.x - 11, y: p.y - 7, width: 22, height: 14)
        NSColor.white.setStroke()
        let outline = NSBezierPath(roundedRect: box, xRadius: 2, yRadius: 2)
        outline.lineWidth = 1.2
        outline.stroke()
        if let u {
            NSColor.white.withAlphaComponent(0.9).setFill()
            CGRect(x: box.minX + u.minX * box.width, y: box.minY + u.minY * box.height,
                   width: u.width * box.width, height: u.height * box.height).fill()
        }
    }
}

/// Hold the trigger modifiers: a dot appears at the cursor with snap sectors around it.
/// Hovering a sector previews where the window will land; release to snap, or release on the dot to cancel.
final class RadialSnap {
    private var window: AXUIElement?
    private var center = CGPoint.zero
    private var timer: Timer?
    private var cursorScreen: NSScreen?
    private let view = RadialView()
    private let preview = Preview()
    private let overlay: NSWindow = {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 300), styleMask: .borderless, backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.level = .statusBar
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        return w
    }()

    func start() {
        overlay.contentView = view
        NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [self] e in flagsChanged(e.modifierFlags) }
    }

    private func flagsChanged(_ f: NSEvent.ModifierFlags) {
        let id = UserDefaults.standard.string(forKey: "radialTrigger") ?? "ctrlCmd"
        let want = radialTriggers.first { $0.id == id }?.flags
        let held = want != nil && f.intersection([.control, .option, .shift, .command, .function]) == want
        if held && timer == nil { show() } else if !held && timer != nil { commit() }
    }

    private func pick() -> String? {
        let p = NSEvent.mouseLocation
        return radialPick(dx: p.x - center.x, dy: p.y - center.y, portrait: view.portrait)
    }

    private func show() {
        guard let w = Window.focused() else { return }
        window = w
        center = NSEvent.mouseLocation
        // The screen under the dot wins, so snapping can also carry a window to another display.
        cursorScreen = NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(center) }
        view.portrait = cursorScreen.map(isPortrait) ?? false
        view.selected = nil
        overlay.setFrame(NSRect(x: center.x - 150, y: center.y - 150, width: 300, height: 300), display: true)
        overlay.orderFrontRegardless()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [self] _ in tick() }
    }

    private func tick() {
        let id = pick()
        guard id != view.selected else { return }
        view.selected = id
        if let id, let w = window, let r = resolve(action(id), w, screen: cursorScreen) { preview.show(r.target) } else { preview.hide() }
    }

    private func commit() {
        timer?.invalidate()
        timer = nil
        overlay.orderOut(nil)
        preview.hide()
        defer { window = nil }
        guard let w = window, let id = pick() else { return }
        apply(action(id), window: w, screen: cursorScreen)
    }
}
