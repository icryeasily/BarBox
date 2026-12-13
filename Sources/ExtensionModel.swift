import Foundation

/// A pin is either a specific system settings pane or the identity of a menu extra.
/// Never stores an executable command, an arbitrary link, a process ID or a screen position.
struct ExtensionPin: Codable, Equatable, Hashable {
    enum Kind: String, Codable { case settings, menu }
    let kind: Kind
    let owner: String
    let key: String
    let title: String
    let icon: String
    var identity: String { kind.rawValue + "|" + owner + "|" + key }
    var name: String { kind == .settings ? L(title) : title }
    var url: URL? {
        guard kind == .settings, let p = Self.system.first(where: { $0.identity == identity }) else { return nil }
        return URL(string:"x-apple.systempreferences:" + p.owner)
    }
    private static func pane(_ title:String, _ icon:String, _ id:String) -> ExtensionPin {
        ExtensionPin(kind:.settings,owner:id,key:"system",title:title,icon:icon)
    }
    static let system: [ExtensionPin] = [
        pane("Wi-Fi","wifi","com.apple.wifi-settings-extension"),
        pane("Bluetooth","wave.3.right.circle","com.apple.BluetoothSettings"),
        pane("Sound","speaker.wave.2.fill","com.apple.Sound-Settings.extension"),
        pane("Battery","battery.100percent","com.apple.Battery-Settings.extension"),
        pane("Displays","display","com.apple.Displays-Settings.extension"),
        pane("Menu bar","menubar.rectangle","com.apple.ControlCenter-Settings.extension"),
        pane("Focus","moon.fill","com.apple.Focus-Settings.extension"),
        pane("AirDrop","airdrop","com.apple.AirDrop-Handoff-Settings.extension"),
        pane("Notifications","bell.fill","com.apple.Notifications-Settings.extension"),
        pane("Network","network","com.apple.Network-Settings.extension"),
        pane("Date & Time","clock","com.apple.Date-Time-Settings.extension"),
        pane("Keyboard","keyboard","com.apple.Keyboard-Settings.extension"),
        pane("Spotlight","magnifyingglass","com.apple.Spotlight-Settings.extension"),
        pane("Siri","waveform.circle","com.apple.Siri-Settings.extension")
    ]
    static func symbol(for identifier:String) -> String {
        let lower = identifier.lowercased().filter { $0.isLetter }
        let symbols = [("wifi","wifi"),("bluetooth","wave.3.right.circle"),
                       ("focus","moon.fill"),("battery","battery.100percent"),("sound","speaker.wave.2.fill"),
                       ("airdrop","airdrop"),("display","display"),("spotlight","magnifyingglass"),
                       ("clock","clock"),("nowplaying","play.circle"),("keyboard","keyboard"),
                       ("weather","cloud.sun.fill"),("siri","waveform.circle"),("timemachine","clock.arrow.circlepath"),
                       ("screenmirroring","rectangle.on.rectangle"),("controlcenter","switch.2")]
        return symbols.first { lower.contains($0.0) }?.1 ?? "menubar.rectangle"
    }
}

struct MenuIdentity {
    let identifier: String
    let label: String
    /// Never pick the first matching process or use an index that can move during a session.
    static func key(for index:Int, in rows:[MenuIdentity]) -> String? {
        guard rows.indices.contains(index) else { return nil }
        let row = rows[index]
        if !row.identifier.isEmpty && rows.filter({ $0.identifier == row.identifier }).count == 1 {
            return "id:" + row.identifier
        }
        if rows.count == 1 { return "single" }
        if !row.label.isEmpty && rows.filter({ $0.label == row.label }).count == 1 {
            return "label:" + row.label
        }
        return nil
    }
}

final class ExtensionStore {
    private let defaults: UserDefaults
    private let key = "barbox.extensionPins.v1"
    private(set) var pins: [ExtensionPin] = []
    init(defaults:UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey:key),
           let saved = try? JSONDecoder().decode([ExtensionPin].self,from:data) {
            var seen = Set<String>()
            for pin in saved where seen.insert(pin.identity).inserted {
                if pin.kind == .settings {
                    if let s = ExtensionPin.system.first(where:{$0.identity == pin.identity}) { pins.append(s) }
                } else if !pin.owner.isEmpty, !pin.title.isEmpty,
                          pin.key == "single" || pin.key.hasPrefix("id:") || pin.key.hasPrefix("label:") {
                    pins.append(pin)
                }
            }
        }
    }
    private func persist() {
        if let data = try? JSONEncoder().encode(pins) { defaults.set(data,forKey:key) }
    }
    func contains(_ pin:ExtensionPin) -> Bool { pins.contains { $0.identity == pin.identity } }
    /// Slot refers to a boundary in the original array, before removing an existing pin.
    func put(_ pin:ExtensionPin, before slot:Int? = nil) {
        guard pin.kind == .menu || pin.url != nil else { return }
        var target = max(0,min(pins.count,slot ?? pins.count))
        if let prior = pins.firstIndex(where:{$0.identity == pin.identity}) {
            if slot == nil { return }
            pins.remove(at:prior)
            if prior < target { target -= 1 }
        }
        pins.insert(pin,at:target)
        persist()
    }
    func remove(_ pin:ExtensionPin) {
        pins.removeAll { $0.identity == pin.identity }
        persist()
    }
    func shift(_ pin:ExtensionPin,by step:Int) {
        guard let i = pins.firstIndex(where:{$0.identity == pin.identity}) else { return }
        let j = min(max(i + step,0),pins.count-1)
        guard i != j else { return }
        pins.insert(pins.remove(at:i),at:j)
        persist()
    }
}

struct BandLayout {
    let band: CGRect
    let appRow: CGRect
    let files: CGRect
    static let bandHeight: CGFloat = 62
    init(size:CGSize, showingApps:Bool) {
        let top = size.height - 50
        band = CGRect(x:0,y:top-Self.bandHeight,width:size.width,height:Self.bandHeight)
        appRow = CGRect(x:0,y:band.minY-60,width:size.width,height:60)
        files = CGRect(x:0,y:42,width:size.width,height:max(0,(showingApps ? appRow.minY : band.minY)-42))
    }
    static func insertion(x: CGFloat, count:Int) -> Int {
        min(count,max(0,Int(floor((x+22)/44))))
    }
}
