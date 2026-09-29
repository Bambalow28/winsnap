import AppKit
import ApplicationServices

/// AX space has a top-left origin anchored to the primary screen; Cocoa is bottom-left.
/// The flip is its own inverse, so one function converts both ways.
func flip(_ r: CGRect) -> CGRect {
    CGRect(x: r.minX, y: NSScreen.screens[0].frame.height - r.maxY, width: r.width, height: r.height)
}

/// Thin wrapper over the Accessibility API. All rects here are AX space.
enum Window {
    static func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    /// Focused window of the frontmost app. The system-wide focused-app query intermittently fails (and some apps
    /// report no focused window), so fall back to the workspace's frontmost app and its main/first window.
    static func focused() -> AXUIElement? {
        var app = attr(AXUIElementCreateSystemWide(), kAXFocusedApplicationAttribute).map { $0 as! AXUIElement }
        if app == nil, let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier {
            app = AXUIElementCreateApplication(pid)
        }
        guard let app else { return nil }
        for name in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            if let w = attr(app, name) { return (w as! AXUIElement) }
        }
        var pid: pid_t = 0
        AXUIElementGetPid(app, &pid)
        return windows(of: pid).first
    }

    /// The window under a Cocoa-space point (the element itself, or the window it belongs to).
    static func at(_ p: CGPoint) -> AXUIElement? {
        var el: AXUIElement?
        let y = NSScreen.screens[0].frame.height - p.y
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(y), &el) == .success,
              let el else { return nil }
        if attr(el, kAXRoleAttribute) as? String == kAXWindowRole { return el }
        return attr(el, kAXWindowAttribute).map { $0 as! AXUIElement }
    }

    static func frame(_ w: AXUIElement) -> CGRect? {
        guard let p = attr(w, kAXPositionAttribute), let s = attr(w, kAXSizeAttribute) else { return nil }
        var pt = CGPoint.zero, sz = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &pt)
        AXValueGetValue(s as! AXValue, .cgSize, &sz)
        return CGRect(origin: pt, size: sz)
    }

    static func title(_ w: AXUIElement) -> String { attr(w, kAXTitleAttribute) as? String ?? "" }

    /// Standard, non-minimized windows of an app.
    static func windows(of pid: pid_t) -> [AXUIElement] {
        let all = attr(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement] ?? []
        return all.filter {
            attr($0, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole
                && attr($0, kAXMinimizedAttribute) as? Bool != true
                && attr($0, "AXFullScreen") as? Bool != true
        }
    }

    static func set(_ w: AXUIElement, _ r: CGRect) {
        var origin = r.origin, size = r.size
        let pos = AXValueCreate(.cgPoint, &origin)!
        let sz = AXValueCreate(.cgSize, &size)!
        // position → size → position: apps clamp the size against the old position, so re-set it after resizing.
        AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, pos)
        AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, sz)
        AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, pos)
    }
}
