import Foundation

/// All coordinates are in global Quartz points. Unknown or fixed items are
/// obstacles, never candidates for an automatic drag.
struct BarSlot: Equatable {
    let key: String
    let frame: CGRect
    var x: CGFloat { frame.midX }
    static let folder = "barbox.folder"
}

struct MenuLocation {
    let pin: ExtensionPin
    let frame: CGRect
    let path: String

    static func wanted(_ locations:[Self], pins:Set<String>, apps:Set<String>) -> Set<String> {
        var selected = Set<String>()
        for item in locations where item.pin.kind == .menu {
            if pins.contains(item.pin.identity) {
                selected.insert(item.pin.identity)
                continue
            }
            // An app alias may have its status item in a nested helper.
            // Never infer an Apple system control from an application alias.
            if !item.pin.owner.hasPrefix("com.apple.") && !item.path.isEmpty &&
               apps.contains(where: { item.path == $0 || item.path.hasPrefix($0 + "/") }) {
                selected.insert(item.pin.identity)
            }
        }
        return selected
    }
    var fixed:Bool {
        let id = pin.owner.lowercased()
        if id == "com.apple.systemuiserver" || id == "com.apple.controlcenter" {
            return ["clock","switch.2","waveform.circle"].contains(pin.icon)
        }
        return id == "com.apple.siri" || id == "com.apple.notificationcenterui"
    }
}

struct ReturnSpot: Codable, Equatable {
    let key: String
    let left: String?
    let right: String?
    let fromRight: CGFloat
}

/// The separator only expands after the entire section on its left has been
/// accounted for. A menu from another app can never qualify by its name alone.
struct BarLayout {
    let slots:[BarSlot]
    let edge:CGRect
    let screen:CGRect
    let safeMinX:CGFloat
    init(slots:[BarSlot], edge:CGRect, screen:CGRect, safeMinX:CGFloat) {
        self.slots = slots.sorted { $0.x < $1.x }
        self.edge = edge
        self.screen = screen
        self.safeMinX = safeMinX
    }
    func find(_ key:String) -> BarSlot? {
        let hits = slots.filter { $0.key == key }
        return hits.count == 1 ? hits.first : nil
    }
    var beforeEdge:Set<String> { Set(slots.filter { $0.x < edge.midX }.map(\.key)) }
    func mayFold(_ selected:Set<String>) -> Bool {
        guard let folder = find(BarSlot.folder), folder.x > edge.midX, edge.minX >= safeMinX else { return false }
        let left = beforeEdge
        return !left.isEmpty && left.isSubset(of:selected) && left.allSatisfy{ find($0) != nil }
    }
    func spot(_ key:String) -> ReturnSpot? {
        guard let icon = find(key), let index = slots.firstIndex(of:icon) else { return nil }
        return ReturnSpot(key:key, left:index > 0 ? slots[index-1].key : nil,
                          right:index+1 < slots.count ? slots[index+1].key : nil,
                          fromRight:screen.maxX-icon.x)
    }
    func restored(_ original:ReturnSpot) -> Bool {
        guard let now = spot(original.key) else { return false }
        if let right = original.right, find(right) != nil { return now.right == right }
        if let left = original.left, find(left) != nil { return now.left == left }
        return abs(now.fromRight-original.fromRight) < 6
    }
    func returnX(_ original:ReturnSpot) -> CGFloat? {
        guard let current = find(original.key), !restored(original) else { return nil }
        if let right = original.right, let near = find(right) { return near.frame.minX + 2 }
        if let left = original.left, let near = find(left) { return near.frame.maxX - 2 }
        // Only use the saved offset when there is still a status item at that spot.
        let prior = screen.maxX-original.fromRight
        guard slots.contains(where: { $0.key != current.key && $0.frame.insetBy(dx:-4,dy:0).minX <= prior && prior <= $0.frame.maxX+4 })
        else { return nil }
        return prior
    }
    func accepts(_ key:String, at destination:CGFloat) -> Bool {
        guard let source = find(key), key.hasPrefix("menu|"),
              source.frame.minX >= safeMinX, source.frame.maxX <= screen.maxX,
              destination.isFinite, destination > safeMinX+2, destination < screen.maxX-2,
              abs(destination-source.x) > 5, source.frame.width >= 8,
              abs(source.frame.midY-edge.midY) <= max(6,edge.height/2) else { return false }
        return true
    }
}

struct ReturnBook {
    static let storageKey = "BarBox.MenuReturnSpots.1"
    private let defaults:UserDefaults
    private(set) var spots:[ReturnSpot]
    init(_ defaults:UserDefaults = .standard) {
        self.defaults = defaults
        spots = defaults.data(forKey:Self.storageKey).flatMap {
            try? JSONDecoder().decode([ReturnSpot].self,from:$0)
        } ?? []
    }
    private func persist() {
        if spots.isEmpty { defaults.removeObject(forKey:Self.storageKey) }
        else if let data = try? JSONEncoder().encode(spots) { defaults.set(data,forKey:Self.storageKey) }
    }
    mutating func remember(_ spot:ReturnSpot) {
        guard !spots.contains(where:{$0.key == spot.key}) else { return }
        spots.append(spot)
        persist()
    }
    mutating func remove(_ key:String) {
        spots.removeAll { $0.key == key }
        persist()
    }
}
