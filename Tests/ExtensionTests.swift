import Foundation

extension StorageTests {
    /// No system menu scan or live app preferences are used in these checks.
    static func verifyExtensions() throws {
        let suite = "BarBoxTests." + UUID().uuidString
        let d = UserDefaults(suiteName:suite)!
        defer { d.removePersistentDomain(forName:suite) }
        let store = ExtensionStore(defaults:d)
        let system = ExtensionPin.system
        try check(store.pins.isEmpty,"new profile has no pins")
        try check(system.count == 14 && Set(system.map(\.identity)).count == 14,"14 distinct settings")
        try check(system.allSatisfy{$0.url?.scheme == "x-apple.systempreferences"},"system settings links only")
        let unknown = ExtensionPin(kind:.settings,owner:"file:///tmp",key:"system",title:"Test",icon:"test")
        store.put(unknown)
        try check(unknown.url == nil && store.pins.isEmpty,"unrecognized links rejected")
        store.put(system[0]); store.put(system[1]); store.put(system[0])
        try check(store.pins == [system[0],system[1]],"no duplicates")
        store.put(system[2],before:1)
        try check(store.pins == [system[0],system[2],system[1]],"pin at drop position")
        store.put(system[0],before:3)
        try check(store.pins == [system[2],system[1],system[0]],"rightward reorder")
        store.shift(system[0],by:-1)
        try check(store.pins == [system[2],system[0],system[1]],"move left by menu")
        store.put(system[1],before:0)
        try check(store.pins.first == system[1],"move to beginning")
        let pin=ExtensionPin(kind:.menu,owner:"test.example",key:"id:sound",title:"Sound",icon:"app")
        store.put(pin)
        try check(pin.url == nil && store.contains(pin),"menu identity independent of settings")
        try check(ExtensionStore(defaults:d).pins == store.pins,"pins persisted in order")
        store.remove(pin)
        try check(!ExtensionStore(defaults:d).contains(pin),"removal persists")
        let first = MenuIdentity(identifier:"wifi",label:"Connected")
        let second = MenuIdentity(identifier:"clock",label:"Time")
        try check(MenuIdentity.key(for:0,in:[first,second]) == "id:wifi" && MenuIdentity.key(for:1,in:[second,first]) == "id:wifi","menu moves retain identity")
        try check(MenuIdentity.key(for:1,in:[first,first]) == nil,"ambiguous menus rejected")
        try check(MenuIdentity.key(for:0,in:[MenuIdentity(identifier:"",label:"")]) == "single","single extra")
        try check(MenuIdentity.key(for:1,in:[first]) == nil,"missing item ignored")
        let a = MenuIdentity(identifier:"shared",label:"Audio")
        let b = MenuIdentity(identifier:"shared",label:"Video")
        try check(MenuIdentity.key(for:1,in:[a,b]) == "label:Video","unique label resolves a shared identifier")
        try check(BandLayout.insertion(x:-9,count:5) == 0 && BandLayout.insertion(x:1100,count:5) == 5,"drop bounds")
        try check(BandLayout.insertion(x:21,count:5) == 0 && BandLayout.insertion(x:22,count:5) == 1,"midpoint separates drop slots")
        for size in [CGSize(width:494,height:358),CGSize(width:730,height:430),CGSize(width:936,height:576)] {
            for apps in [true,false] {
                let b=BandLayout(size:size,showingApps:apps)
                let ceiling=apps ? b.appRow.minY : b.band.minY
                try check(b.band.maxY == size.height-50 && b.files.maxY == ceiling && b.files.minY==42 && b.files.height>=144 && b.band.height == 62 && b.appRow.maxY == b.band.minY,"layout \(Int(size.width)), apps \(apps)")
                try check(!PullTarget.canDrop(point:CGPoint(x:18,y:b.band.midY),content:b.files),"extension band cannot swallow an app drop")
            }
        }
        let key = "barbox.extensionPins.v1"
        let oldData = try JSONEncoder().encode([system[0],system[0],unknown,pin])
        d.set(oldData,forKey:key)
        try check(ExtensionStore(defaults:d).pins == [system[0],pin],"ignore stale and duplicate pins on restore")
        d.set(Data([0x00,0x01]),forKey:key)
        try check(ExtensionStore(defaults:d).pins.isEmpty,"recover safely from corrupt defaults")
    }
}
