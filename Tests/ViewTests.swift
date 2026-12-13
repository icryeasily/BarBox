import AppKit

/// Exercise actual AppKit views without registering hotkeys, displaying windows,
/// reading the live box, scanning menu extras or requesting any permissions.
@main
struct ViewTests {
    static var count = 0
    static func check(_ condition:Bool, _ title:String) {
        precondition(condition,title)
        print("OK",title)
        count += 1
    }
    static func descendants(_ view:NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        precondition(Bundle.main.bundleIdentifier == nil && !MenuExtras.supported)
        let defaults = UserDefaults.standard
        let key = "barbox.extensionPins.v1"
        let snapshot = defaults.data(forKey:key)
        defaults.removeObject(forKey:key)
        defer { defaults.set(snapshot,forKey:key) }
        let view = BoxView(frame:NSRect(x:0,y:0,width:730,height:430))
        let pins = ExtensionPin.system
        let picker = view.extensionPicker
        let band = view.band
        band.changed = { [weak picker] in picker?.updateSelection() }
        check(band.store.pins.isEmpty && picker.isHidden,"empty band and closed picker")
        for size in WindowSize.allCases {
            var s=size.dimensions
            s.height += BandLayout.bandHeight
            view.setFrameSize(s)
            view.shelf.isHidden = true
            view.needsLayout = true
            view.layoutSubtreeIfNeeded()
            check(band.frame.maxY == s.height - 50 && band.frame.height == 62,"band below toolbar \(Int(s.width))")
            check(view.scroll.frame.maxY == band.frame.minY && view.scroll.frame.minY == 42,"files below shortcuts \(Int(s.width))")
            picker.present(band)
            view.needsLayout = true
            view.layoutSubtreeIfNeeded()
            check(picker.frame == view.scroll.frame && !picker.isHidden,"picker replaces body \(Int(s.width))")
            let rows = descendants(picker).filter { $0.toolTip?.contains(L("Click or drag up")) == true }
            check(rows.count == 14 && rows.allSatisfy{ $0.frame.width > 145 && $0.frame.height > 32 },"14 settings cells fit \(Int(s.width))")
            if let row = rows.first {
                let added = row.accessibilityPerformPress()
                check(added && band.store.pins.first == pins[0],"click adds pin \(Int(s.width))")
                let removed = row.accessibilityPerformPress()
                check(removed && band.store.pins.isEmpty,"second click removes pin \(Int(s.width))")
            }
            picker.dismiss()
            view.shelf.isHidden = false
            view.needsLayout = true
            view.layoutSubtreeIfNeeded()
            check(view.scroll.frame.maxY == view.shelf.frame.minY && view.shelf.frame.maxY == band.frame.minY,"app targets stay below extensions \(Int(s.width))")
            view.shelf.isHidden = true
        }
        pins.forEach { band.toggle($0) }
        check(band.store.pins.count == 14,"all 14 shortcuts can be added")
        let reloaded = ExtensionBand(frame:band.frame)
        check(reloaded.store.pins == pins,"new band restores all 14 in order")
        print("\(count) AppKit checks passed")
    }
}
