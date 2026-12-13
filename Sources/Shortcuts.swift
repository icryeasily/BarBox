import AppKit
import Carbon.HIToolbox

struct Shortcut: Codable, Equatable {
    let code: UInt32
    let flags: UInt32
    let key: String
    static let toggle = Shortcut(code: UInt32(kVK_ANSI_E), flags: UInt32(cmdKey|shiftKey), key:"E")
    static let zoom = Shortcut(code: UInt32(kVK_ANSI_F), flags: UInt32(cmdKey|shiftKey), key:"F")
    var label: String {
        var t = ""
        if flags & UInt32(controlKey) != 0 { t += "⌃" }
        if flags & UInt32(optionKey) != 0 { t += "⌥" }
        if flags & UInt32(shiftKey) != 0 { t += "⇧" }
        if flags & UInt32(cmdKey) != 0 { t += "⌘" }
        return t + key
    }
    static func recording(_ event:NSEvent) -> Shortcut? {
        let f = event.modifierFlags
        var flags:UInt32 = 0
        if f.contains(.command) { flags |= UInt32(cmdKey) }
        if f.contains(.option) { flags |= UInt32(optionKey) }
        if f.contains(.control) { flags |= UInt32(controlKey) }
        if f.contains(.shift) { flags |= UInt32(shiftKey) }
        guard !f.intersection([.command,.option,.control]).isEmpty,
              let name = event.charactersIgnoringModifiers?.uppercased(), name.count == 1,
              name.rangeOfCharacter(from:.alphanumerics) != nil else { return nil }
        return Shortcut(code: UInt32(event.keyCode),flags:flags,key:name)
    }
}

final class HotKeys {
    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    var onKey: ((UInt32) -> Void)?
    static let signature: OSType = 0x42425831
    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context -> OSStatus in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                      EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&key)
            guard status == noErr, key.signature == HotKeys.signature else { return OSStatus(eventNotHandledErr) }
            let keys = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            keys.onKey?(key.id)
            return noErr
        },1,&spec,Unmanaged.passUnretained(self).toOpaque(),&handler)
    }
    func reset() { refs.forEach { UnregisterEventHotKey($0) }; refs.removeAll() }
    func bind(_ keys: [Shortcut?]) -> [Int] {
        reset()
        var failed: [Int] = []
        for (i,key) in keys.enumerated() {
            guard let key else { continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.signature, id:UInt32(i))
            let status = RegisterEventHotKey(key.code,key.flags,id,GetApplicationEventTarget(),0,&ref)
            if status == noErr, let ref { refs.append(ref) } else { failed.append(i) }
        }
        return failed
    }
    deinit { reset(); if let handler { RemoveEventHandler(handler) } }
}
