<p align="center">
  <img src="docs/icon.png" width="128" alt="WinSnap app icon">
</p>

<h1 align="center">WinSnap</h1>

<p align="center">A small macOS window manager. Snap windows with hotkeys, a radial menu, or by dragging to an edge.</p>

<p align="center"><sub>macOS · Swift · no dependencies</sub></p>

## What it does

- **Hotkeys** (⌃⌥ + key): arrows = halves, U I J K = quarters, D F G = thirds, E T = two-thirds, ↩ maximize, C center, ⌫ restore, ⌃⌥⌘ ← → = previous/next display. Remap them in Settings.
- **Radial snap:** hold ⌃⌘, move toward a sector, release. Hovering a sector previews where the window lands.
- **Drag to edge:** edges snap halves, corners snap quarters, the top edge maximizes.
- **Portrait screens:** thirds become top / middle / bottom.
- **Display memory:** window positions are saved per display setup and restored after unplugging, docking or waking.
- **Saved layouts, launch at login, hidden menu bar icon.**

## Build

```bash
./build.sh install
```

This builds `WinSnap.app`, copies it to `/Applications` and launches it. Grant it access in System Settings → Privacy & Security → Accessibility.

`./build.sh` signs with your first Apple Development certificate (or `SIGN_ID`), so the Accessibility grant survives rebuilds. Without one it signs ad-hoc.

Run `.build/release/WinSnap --selftest` to check the layout math.
