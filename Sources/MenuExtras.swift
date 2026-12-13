import AppKit
#if MENU_ACCESS
import ApplicationServices
#endif

/// Discovery and activation are scoped to the AX extras menu bar only.
/// Geometry is used by BarParking only for the selected, identifiable icons.
enum MenuExtras {
    #if MENU_ACCESS
    static let supported = true
    static var authorized: Bool { AXIsProcessTrusted() }
    static func requestAccess() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
    }
    private struct Owner {
        let id: String
        let name: String
        let pid: pid_t
        let path: String
    }
    private static func running(_ filter:String? = nil) -> [Owner] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard let id = app.bundleIdentifier, !id.isEmpty,
                  id != "dev.icryeasily.BarBox", id != "dev.icryeasily.BarBoxMenus",
                  !app.isTerminated, app.processIdentifier > 0,
                  filter == nil || id == filter,
                  app.activationPolicy != .prohibited || ["com.apple.controlcenter","com.apple.systemuiserver","com.apple.Spotlight"].contains(id)
            else { return nil }
            return Owner(id:id,name:app.localizedName ?? id,pid:app.processIdentifier,
                         path:app.bundleURL?.standardizedFileURL.path ?? app.executableURL?.path ?? "")
        }
    }
    private static func value(_ element:AXUIElement,_ key:CFString) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element,key,&result) == .success else { return nil }
        return result
    }
    private static func string(_ element:AXUIElement,_ key:CFString) -> String {
        let raw = (value(element,key) as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
        return String(raw.prefix(180))
    }
    private static func entries(_ owner:Owner) -> [(ExtensionPin,AXUIElement,String)] {
        guard authorized else { return [] }
        let app = AXUIElementCreateApplication(owner.pid)
        AXUIElementSetMessagingTimeout(app,0.22)
        guard let ref = value(app,kAXExtrasMenuBarAttribute as CFString),
              CFGetTypeID(ref) == AXUIElementGetTypeID() else { return [] }
        let extras = ref as! AXUIElement
        AXUIElementSetMessagingTimeout(extras,0.22)
        guard let children = value(extras,kAXChildrenAttribute as CFString) as? [AXUIElement] else { return [] }
        let elements = children.prefix(100).filter { element in
            AXUIElementSetMessagingTimeout(element,0.20)
            let role = string(element,kAXRoleAttribute as CFString)
            return role == "AXMenuBarItem" || role == "AXMenuButton" || role == "AXButton"
        }
        let rows = elements.map { element -> MenuIdentity in
            let identifier = string(element,kAXIdentifierAttribute as CFString)
            let desc = string(element,kAXDescriptionAttribute as CFString)
            let text = desc.isEmpty ? string(element,kAXTitleAttribute as CFString) : desc
            return MenuIdentity(identifier:identifier,label:text)
        }
        return rows.indices.compactMap { index in
            guard let key = MenuIdentity.key(for:index,in:rows) else { return nil }
            let element = elements[index]
            guard (value(element,kAXEnabledAttribute as CFString) as? Bool) != false else { return nil }
            var names: CFArray?
            guard AXUIElementCopyActionNames(element,&names) == .success,
                  let actions = names as? [String],
                  let action = [kAXShowMenuAction,kAXPressAction].first(where: { actions.contains($0) })
            else { return nil }
            let row = rows[index]
            let appName = owner.name
            let system = ["com.apple.controlcenter","com.apple.systemuiserver"].contains(owner.id)
            let caption = row.label.isEmpty ? row.identifier : row.label
            let title: String
            if !system && rows.count == 1 { title = appName }
            else if caption.isEmpty { title = appName }
            else { title = system ? caption : "\(appName) · \(caption)" }
            let symbol = system ? ExtensionPin.symbol(for:row.identifier + " " + caption) : "app"
            let p = ExtensionPin(kind:.menu,owner:owner.id,key:key,title:String(title.prefix(86)),icon:symbol)
            return (p,element,action)
        }
    }
    private static func geometry(_ item:AXUIElement) -> CGRect? {
        guard let a = value(item,kAXPositionAttribute as CFString),
              let b = value(item,kAXSizeAttribute as CFString),
              CFGetTypeID(a) == AXValueGetTypeID(), CFGetTypeID(b) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(a as! AXValue,.cgPoint,&point),
              AXValueGetValue(b as! AXValue,.cgSize,&size),
              size.width >= 6, size.height > 0 else { return nil }
        return CGRect(origin:point,size:size)
    }
    /// Read only the bounds of real extras, with no AX action and no capture.
    static func locations() async -> [MenuLocation] {
        guard authorized else { return [] }
        let owners = running()
        return await withCheckedContinuation { reply in
            queue.async {
                let found = owners.flatMap { app -> [MenuLocation] in
                    entries(app).compactMap { pin,element,_ in
                        guard let frame = geometry(element) else { return nil }
                        return MenuLocation(pin:pin,frame:frame,path:app.path)
                    }
                }
                let groups = Dictionary(grouping:found,by: { $0.pin.identity })
                reply.resume(returning:found.filter { groups[$0.pin.identity]?.count == 1 })
            }
        }
    }
    private static let queue = DispatchQueue(label:"dev.icryeasily.BarBoxMenus.extras",qos:.userInitiated)
    static func scan(_ completion:@escaping ([ExtensionPin])->Void) {
        guard authorized else { completion([]); return }
        let owners = running()
        queue.async {
            let raw = owners.flatMap { entries($0).map(\.0) }
            let groups = Dictionary(grouping:raw,by:\.identity)
            let pins = raw.filter { groups[$0.identity]?.count == 1 }.sorted {
                $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
            DispatchQueue.main.async { completion(authorized ? pins : []) }
        }
    }
    static func press(_ pin:ExtensionPin, completion:@escaping (Bool)->Void) {
        guard pin.kind == .menu, authorized else { completion(false); return }
        let owners = running(pin.owner)
        let deadline = ProcessInfo.processInfo.systemUptime + 3
        queue.async {
            let found = owners.flatMap { entries($0) }.filter { $0.0.identity == pin.identity }
            guard found.count == 1, let (_,element,action) = found.first, authorized,
                  ProcessInfo.processInfo.systemUptime < deadline else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            AXUIElementSetMessagingTimeout(element,1.5)
            let result = AXUIElementPerformAction(element,action as CFString)
            // A menu may remain modal until dismissed. Do not retry an uncertain
            // action or bring BarBox to the foreground on top of that menu.
            let acceptedOrPending = result == .success || result == .cannotComplete
            DispatchQueue.main.async { completion(acceptedOrPending) }
        }
    }
    #else
    static let supported = false
    static let authorized = false
    static func requestAccess() {}
    static func scan(_ completion:@escaping ([ExtensionPin])->Void) { completion([]) }
    static func press(_ pin:ExtensionPin,completion:@escaping (Bool)->Void) { completion(false) }
    #endif
}
