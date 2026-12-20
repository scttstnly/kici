import Carbon
import Foundation

/// A global hotkey via Carbon's RegisterEventHotKey (no Accessibility permission needed).
final class HotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void
    private let number: UInt32

    /// Default: ⌃⌥K ("call kici"). Give each hotkey its own `number`.
    init?(keyCode: UInt32 = UInt32(kVK_ANSI_K), modifiers: UInt32 = UInt32(controlKey | optionKey), number: UInt32 = 1,
          action: @escaping () -> Void) {
        self.action = action
        self.number = number
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let userData, let event else { return noErr }
            // every hotkey's handler sees every hotkey press: act only on our own
            var hid = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hid)
            let me = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
            guard hid.id == me.number else { return OSStatus(eventNotHandledErr) }
            me.action()
            return noErr
        }, 1, &spec, me, &handler)
        let id = EventHotKeyID(signature: OSType(0x6B69_6369), id: number)      // 'kici'
        guard installed == noErr,
              RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr else { return nil }
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}
