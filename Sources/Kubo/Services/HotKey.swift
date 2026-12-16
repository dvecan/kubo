import Carbon.HIToolbox

/// ⌃⌘K from any app. Carbon's hot keys need no Accessibility permission, unlike an event monitor.
enum HotKey {
    nonisolated(unsafe) private static var action: () -> Void = {}

    static func register(_ action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in HotKey.action(); return noErr }, 1, &spec, nil, nil)
        var ref: EventHotKeyRef?
        RegisterEventHotKey(UInt32(kVK_ANSI_K), UInt32(controlKey | cmdKey), EventHotKeyID(signature: OSType(0x4B75626F), id: 1),
                            GetApplicationEventTarget(), 0, &ref)
    }
}
