import AppKit

/// No real status item, AX query, application launch, click or pointer event.
@MainActor
private final class SimulatedBar:BarSurface {
    static let marker = "marker"
    var authorized = true, exists = false, folded = false
    var manual:()->Void = {}
    var moves = [String](), presses = [String](), folds = [Set<String>]()
    var order = [String]()
    var known = [String:(ExtensionPin,String)]()
    var blocked = false, geometry = true
    var foldAccepted = true
    var safe:CGFloat = 450
    var afterMove:(()->Void)?
    var hidden:Set<String> {
        guard folded, let index = order.firstIndex(of:Self.marker) else { return [] }
        return Set(order.prefix(index))
    }
    func attach() {
        if !exists { order.insert(Self.marker,at:0) }
        exists = true
    }
    func settle() async { await Task.yield() }
    func reveal() { folded = false }
    func verifyFold() -> Bool { folded && foldAccepted }
    func fold() { folded = true; folds.append(hidden) }
    func detach() { reveal(); exists = false; order.removeAll { $0 == Self.marker } }
    func frame(_ i:Int) -> CGRect {
        CGRect(x:1200-(order.count-i)*32,y:0,width:32,height:24)
    }
    func locations() async -> [MenuLocation] {
        order.enumerated().compactMap { i,key in
            guard let (pin,path) = known[key] else { return nil }
            return MenuLocation(pin:pin,frame:frame(i),path:path)
        }
    }
    func layout(_ items:[MenuLocation]) -> BarLayout? {
        guard geometry, let e = order.firstIndex(of:Self.marker), !folded else { return nil }
        let slots = order.enumerated().compactMap { i,k in
            k == Self.marker ? nil : BarSlot(key:k,frame:frame(i))
        }
        return BarLayout(slots:slots,edge:frame(e),screen:CGRect(x:0,y:0,width:1200,height:800),safeMinX:safe)
    }
    func move(_ key:String, layout:BarLayout, to x:CGFloat) async -> Bool {
        moves.append(key)
        guard !blocked, let i = order.firstIndex(of:key), layout.accepts(key,at:x) else { return false }
        let target = order.indices.first { frame($0).midX > x } ?? order.count
        order.remove(at:i)
        order.insert(key,at:target > i ? target-1 : target)
        afterMove?()
        await Task.yield()
        return true
    }
    func press(_ pin:ExtensionPin, completion:@escaping (Bool)->Void) {
        presses.append(pin.identity)
        completion(order.contains(pin.identity) && !hidden.contains(pin.identity))
    }
}

@main @MainActor
struct ParkingTests {
    static var count = 0
    static func check(_ ok:Bool,_ name:String) {
        guard ok else { print("FAIL:",name); exit(1) }
        count += 1
        print("OK",name)
    }
    static func drain(_ c:BarParking) async {
        for _ in 0..<500 where c.busy { await Task.yield() }
        check(!c.busy,"controller settled")
    }
    static func main() async {
        let suite = "BarBox.FakeBar." + UUID().uuidString
        let d = UserDefaults(suiteName:suite)!
        defer { d.removePersistentDomain(forName:suite) }
        let g = ExtensionPin(kind:.menu,owner:"com.logi.ghub.agent",key:"single",title:"G HUB",icon:"app")
        let m = ExtensionPin(kind:.menu,owner:"dev.test.music",key:"id:output",title:"Music",icon:"app")
        let wifi = ExtensionPin(kind:.menu,owner:"com.apple.controlcenter",key:"id:wifi",title:"Wi-Fi",icon:"wifi")
        let fixed = ExtensionPin(kind:.menu,owner:wifi.owner,key:"id:Clock",title:"Clock",icon:"clock")
        let alias = URL(fileURLWithPath:"/Applications/lghub.app")
        let gPath = alias.path + "/Contents/MacOS/lghub_agent.app/Contents/MacOS/lghub_system_tray"
        let initial = [BarSlot.folder,"weather",g.identity,m.identity,wifi.identity,fixed.identity]
        let b = SimulatedBar()
        b.order = initial
        b.known = [g.identity:(g,gPath),m.identity:(m,"/Applications/MusicTest.app"),
                   wifi.identity:(wifi,"/System/Library/CoreServices/ControlCenter.app"),
                   fixed.identity:(fixed,"/System/Library/CoreServices/ControlCenter.app")]
        let entries = await b.locations()
        check(MenuLocation.wanted(entries,pins:[],apps:[alias.path]) == [g.identity],"G HUB nested helper by app alias")
        check(MenuLocation.wanted(entries,pins:[],apps:["/Applications/lghub","/System/Library/CoreServices/ControlCenter.app"]).isEmpty,"reject partial paths and Apple aliases")
        check(entries.first(where:{$0.pin == fixed})?.fixed == true,"fixed control")
        b.attach()
        let row = b.layout(entries)!
        let spot = row.spot(g.identity)!
        check(spot.left == "weather" && spot.right == m.identity,"remember both neighbours")
        check(!row.accepts(g.identity,at:430) && !row.accepts("weather",at:680),"no notch crossing or unidentified drags")
        check(!row.mayFold([g.identity]),"never fold an empty segment")
        b.order.insert("weather",at:0)
        check(!b.layout(entries)!.mayFold([g.identity]),"unselected neighbour blocks collapse")
        b.order[0] = g.identity
        check(!b.layout(entries)!.mayFold([g.identity]),"ambiguous identities block collapse")
        b.order.removeFirst()
        b.detach()
        let c = BarParking(surface:b,defaults:d)
        c.update([g],applications:[])
        await drain(c)
        check(b.hidden == [g.identity] && b.presses.isEmpty,"only G HUB hidden, no activation")
        check(ReturnBook(d).spots == [spot],"original position saved")
        c.retry()
        await drain(c)
        check(ReturnBook(d).spots == [spot] && b.moves.count == 1,"refresh never overwrites origin or repeats drag")
        var opened = false
        c.open(g) { opened = $0 }
        for _ in 0..<100 where !opened { await Task.yield() }
        check(opened && b.presses == [g.identity] && b.hidden.isEmpty,"reveal before a single simulated menu action")
        c.update([g,m])
        await drain(c)
        check(b.hidden == [g.identity,m.identity],"two saved menus")
        c.update([m])
        await drain(c)
        check(b.hidden == [m.identity] && b.order.suffix(3) == [g.identity,wifi.identity,fixed.identity],"unpin one, park the remaining one")
        c.setEnabled(false)
        await drain(c)
        check(b.order == initial && !b.exists && ReturnBook(d).spots.isEmpty,"toggle restores order and removes divider")
        check(!BarParking(surface:SimulatedBar(),defaults:d).enabled,"preference survives restart")
        c.setEnabled(true)
        c.update([m,g],applications:[alias])
        await drain(c)
        check(b.hidden == [m.identity,g.identity],"pin and alias deduplicate")
        var replied = false
        check(c.prepareForQuit({ replied = true }),"quit waits until reverse moves finish")
        await drain(c)
        check(replied && b.order == initial && !b.exists && ReturnBook(d).spots.isEmpty,"quit reconstructs exact order")
        check(b.moves.allSatisfy{ $0 == g.identity || $0 == m.identity } && b.presses.count == 1,"neighbours untouched")
        let f = BarParking(surface:b,defaults:d)
        b.blocked = true
        f.update([g])
        await drain(f)
        check(f.needsHelp && f.manualPossible && b.hidden.isEmpty,"denied drag keeps everything visible")
        b.order.removeAll { $0 == g.identity }
        b.order.insert(g.identity,at:0)
        b.manual()
        await drain(f)
        check(b.hidden == [g.identity],"manual placement verified")
        b.blocked = false
        f.update([])
        await drain(f)
        check(b.order == initial && !b.exists,"manual placement restored on unpin")
        let before = b.moves.count
        b.authorized = false
        f.update([g])
        await drain(f)
        check(!b.exists && b.moves.count == before,"no accessibility, no action")
        b.authorized = true
        b.geometry = false
        f.checkAccess()
        await drain(f)
        check(!b.exists && b.moves.count == before,"unavailable geometry fails visible")
        b.geometry = true
        f.update([fixed, ExtensionPin.system[0]])
        await drain(f)
        check(!b.exists && b.moves.count == before,"settings and fixed items never dragged")
        f.update([],applications:[alias])
        await drain(f)
        check(b.hidden == [g.identity],"application alias without explicit menu")
        f.update([],applications:[])
        await drain(f)
        check(b.order == initial && !b.exists,"removing alias restores icon")
        b.afterMove = { [weak f] in b.afterMove = nil; f?.update([]) }
        f.update([g])
        await drain(f)
        check(b.order == initial && !b.exists,"undo pin change during gesture")
        b.foldAccepted = false
        f.update([g])
        await drain(f)
        check(b.hidden.isEmpty && f.needsHelp,"failed visual verification reopens section")
        b.foldAccepted = true
        f.update([])
        await drain(f)
        check(b.order == initial && !b.exists,"restore after failed fold")
        let q = BarParking(surface:b,defaults:d)
        var quit = false
        b.afterMove = { [weak q] in b.afterMove = nil; _ = q?.prepareForQuit { quit = true } }
        q.update([g,m])
        await drain(q)
        check(quit && b.order == initial && !b.exists,"quit during move")
        let lost = BarParking(surface:b,defaults:d)
        lost.update([g])
        await drain(lost)
        b.blocked = true
        _ = lost.prepareForQuit({})
        await drain(lost)
        check(!b.exists && b.hidden.isEmpty && ReturnBook(d).spots.count == 1,"refused restoration reveals items and leaves recovery record")
        b.blocked = false
        let recover = BarParking(surface:b,defaults:d)
        recover.update([])
        await drain(recover)
        check(!b.exists && b.order == initial && ReturnBook(d).spots.isEmpty,"next session recovers pending order")
        print(count,"parking checks passed")
    }
}

