import Carbon.HIToolbox

// Carbon hotkeys need no extra permission (unlike an event tap) and work while another app is focused.
private var handlers: [UInt32: () -> Void] = [:]
private var refs: [EventHotKeyRef] = []
private var installed = false

func unregisterHotKeys() {
    for r in refs { UnregisterEventHotKey(r) }
    refs = []
    handlers = [:]
}

/// (Re)registers every bound action. Call after bindings change.
func registerHotKeys() {
    unregisterHotKeys()
    if !installed {
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            handlers[id.id]?()
            return noErr
        }, 1, &spec, nil, nil)
    }
    for (i, a) in actions.enumerated() {
        guard let s = Bindings.shared.map[a.id] else { continue }
        let id = UInt32(i)
        handlers[id] = { apply(a) }
        var ref: EventHotKeyRef?
        if RegisterEventHotKey(s.keyCode, s.mods, EventHotKeyID(signature: 0x57534E50, id: id),
                               GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
            refs.append(ref)
        }
    }
}
