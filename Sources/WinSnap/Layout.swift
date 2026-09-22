import AppKit
import Carbon.HIToolbox

enum Kind {
    case unit(CGRect)   // fraction of the screen's visible frame, origin bottom-left (Cocoa)
    case strip(CGFloat, CGFloat) // start/length along the long axis: columns on landscape screens, rows (top first) on portrait
    case center         // keep size, center on the current screen
    case display(Int)   // move to the next (+1) / previous (-1) screen, keeping relative position and size
    case restore        // back to the frame before our first snap
}

struct Action {
    let id: String
    let title: String
    let kind: Kind
    let shortcut: Shortcut
}

private let co = UInt32(controlKey | optionKey)
private let coc = co | UInt32(cmdKey)

private func a(_ id: String, _ title: String, _ kind: Kind, _ key: UInt32, _ label: String, _ mods: UInt32 = co) -> Action {
    Action(id: id, title: title, kind: kind, shortcut: Shortcut(keyCode: key, mods: mods, label: label))
}

private func u(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Kind { .unit(CGRect(x: x, y: y, width: w, height: h)) }

// Defaults follow Rectangle: ctrl+opt+arrows = halves, UIJK = quarters, DFG = thirds, ET = two-thirds.
let actions: [Action] = [
    a("leftHalf", "Left Half", u(0, 0, 0.5, 1), 123, "←"),
    a("rightHalf", "Right Half", u(0.5, 0, 0.5, 1), 124, "→"),
    a("topHalf", "Top Half", u(0, 0.5, 1, 0.5), 126, "↑"),
    a("bottomHalf", "Bottom Half", u(0, 0, 1, 0.5), 125, "↓"),
    a("topLeft", "Top Left", u(0, 0.5, 0.5, 0.5), 32, "U"),
    a("topRight", "Top Right", u(0.5, 0.5, 0.5, 0.5), 34, "I"),
    a("bottomLeft", "Bottom Left", u(0, 0, 0.5, 0.5), 38, "J"),
    a("bottomRight", "Bottom Right", u(0.5, 0, 0.5, 0.5), 40, "K"),
    a("firstThird", "First Third (Left / Top)", .strip(0, 1.0 / 3), 2, "D"),
    a("centerThird", "Middle Third", .strip(1.0 / 3, 1.0 / 3), 3, "F"),
    a("lastThird", "Last Third (Right / Bottom)", .strip(2.0 / 3, 1.0 / 3), 5, "G"),
    a("firstTwoThirds", "First Two Thirds", .strip(0, 2.0 / 3), 14, "E"),
    a("lastTwoThirds", "Last Two Thirds", .strip(1.0 / 3, 2.0 / 3), 17, "T"),
    a("maximize", "Maximize", u(0, 0, 1, 1), 36, "↩"),
    a("center", "Center", .center, 8, "C"),
    a("restore", "Restore", .restore, 51, "⌫"),
    a("nextDisplay", "Next Display", .display(1), 124, "→", coc),
    a("prevDisplay", "Previous Display", .display(-1), 123, "←", coc),
]

func action(_ id: String) -> Action { actions.first { $0.id == id }! }

/// Portrait screens get row-based strips (top / middle / bottom) instead of columns.
/// Setting "orientation": auto (by screen shape), horizontal, or vertical.
func isPortrait(_ s: NSScreen) -> Bool {
    switch UserDefaults.standard.string(forKey: "orientation") {
    case "vertical": return true
    case "horizontal": return false
    default: return s.frame.height > s.frame.width
    }
}

func stripUnit(_ start: CGFloat, _ len: CGFloat, portrait: Bool) -> CGRect {
    portrait ? CGRect(x: 0, y: 1 - start - len, width: 1, height: len) : CGRect(x: start, y: 0, width: len, height: 1)
}

/// The screen fraction (origin bottom-left) a region-type action fills; nil for the others.
func region(_ kind: Kind, portrait: Bool) -> CGRect? {
    switch kind {
    case .unit(let u): return u
    case .strip(let start, let len): return stripUnit(start, len, portrait: portrait)
    default: return nil
    }
}

/// Cocoa-space rect a region/center action wants on `screen`. `cur` is the window's current Cocoa frame.
func frame(for kind: Kind, cur: CGRect, on screen: NSScreen) -> CGRect {
    let v = screen.visibleFrame
    if let u = region(kind, portrait: isPortrait(screen)) {
        return CGRect(x: v.minX + u.minX * v.width, y: v.minY + u.minY * v.height,
                      width: u.width * v.width, height: u.height * v.height)
    }
    if case .center = kind {
        return CGRect(x: v.midX - cur.width / 2, y: v.midY - cur.height / 2, width: cur.width, height: cur.height)
    }
    return cur
}

// Per window (keyed by CFHash): where we last put it, and where it was before our first snap.
// A differing current frame means the user moved it since, so that frame becomes the new "original".
private var lastSet: [CFHashCode: CGRect] = [:]
private var original: [CFHashCode: CGRect] = [:]

/// Where `a` would put window `w`: `target` is Cocoa space, `cur` the window's AX frame. nil if it can't apply.
func resolve(_ a: Action, _ w: AXUIElement, screen forced: NSScreen?) -> (target: CGRect, cur: CGRect, isRestore: Bool)? {
    guard let cur = Window.frame(w) else { return nil }
    let c = flip(cur)
    let screens = NSScreen.screens.sorted { $0.frame.minX < $1.frame.minX }
    let here = screens.firstIndex { $0.frame.contains(CGPoint(x: c.midX, y: c.midY)) } ?? 0
    switch a.kind {
    case .restore:
        guard let o = original[CFHash(w)] else { return nil }
        return (flip(o), cur, true)
    case .display(let step):
        guard screens.count > 1 else { return nil }
        let s = screens[here].visibleFrame
        let d = screens[(here + step + screens.count) % screens.count].visibleFrame
        return (CGRect(x: d.minX + (c.minX - s.minX) / s.width * d.width, y: d.minY + (c.minY - s.minY) / s.height * d.height,
                       width: c.width / s.width * d.width, height: c.height / s.height * d.height), cur, false)
    default:
        return (frame(for: a.kind, cur: c, on: forced ?? screens[here]), cur, false)
    }
}

/// `window`/`screen`/`prior` let drag- and radial-snap target a specific window, screen and pre-drag frame.
func apply(_ a: Action, window: AXUIElement? = nil, screen forced: NSScreen? = nil, prior: CGRect? = nil) {
    guard let w = window ?? Window.focused(), let r = resolve(a, w, screen: forced) else { return NSSound.beep() }
    let key = CFHash(w)
    if !r.isRestore && lastSet[key] != r.cur { original[key] = prior ?? r.cur }
    Window.set(w, flip(r.target.integral))
    lastSet[key] = Window.frame(w)  // read back: apps may clamp to their min/max size
    DisplayMemory.shared.snapshot()
}

/// Pure check used by `--selftest`, kept next to the code it guards.
func selfTest() {
    let f = CGRect(x: 0, y: 0, width: 1000, height: 800)
    precondition(zoneID(CGPoint(x: 0, y: 400), in: f) == "leftHalf")
    precondition(zoneID(CGPoint(x: 0, y: 799), in: f) == "topLeft")
    precondition(zoneID(CGPoint(x: 500, y: 799), in: f) == "maximize")
    precondition(zoneID(CGPoint(x: 999, y: 0), in: f) == "bottomRight")
    precondition(zoneID(CGPoint(x: 500, y: 400), in: f) == nil)
    precondition(zoneID(CGPoint(x: 500, y: 0), in: f) == nil)
    for portrait in [false, true] {
        precondition(radialPick(dx: 50, dy: 0, portrait: portrait) == "rightHalf")
        precondition(radialPick(dx: 0, dy: 50, portrait: portrait) == "topHalf")
        precondition(radialPick(dx: -40, dy: -40, portrait: portrait) == "bottomLeft")
        precondition(radialPick(dx: 10, dy: 0, portrait: portrait) == nil)
        precondition(rings(portrait: portrait).joined().allSatisfy { id in actions.contains { $0.id == id } })
    }
    precondition(radialPick(dx: 0, dy: 90, portrait: false) == "maximize")
    precondition(radialPick(dx: 0, dy: 90, portrait: true) == "firstThird")
    precondition(radialPick(dx: 0, dy: -90, portrait: true) == "lastThird")
    let top = stripUnit(0, 1.0 / 3, portrait: true), left = stripUnit(0, 1.0 / 3, portrait: false)
    precondition(abs(top.minY - 2.0 / 3) < 1e-9 && top.width == 1)
    precondition(left.minX == 0 && left.height == 1)
    precondition(Set(actions.map(\.id)).count == actions.count)
    print("selftest ok")
}
