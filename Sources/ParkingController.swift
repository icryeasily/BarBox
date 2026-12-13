#if MENU_ACCESS
import AppKit

/// All calls that can affect the real bar are behind this interface. The
/// coordinator tests use a model of the menu bar and an isolated defaults suite.
@MainActor
protocol BarSurface: AnyObject {
    var authorized:Bool { get }
    var exists:Bool { get }
    var folded:Bool { get }
    var manual:()->Void { get set }
    func attach()
    func reveal()
    func fold()
    func verifyFold() -> Bool
    func detach()
    func locations() async -> [MenuLocation]
    func layout(_ items:[MenuLocation]) -> BarLayout?
    func move(_ key:String, layout:BarLayout, to x:CGFloat) async -> Bool
    func press(_ pin:ExtensionPin, completion:@escaping (Bool)->Void)
    func settle() async
}

extension StatusBoundary:BarSurface {
    var authorized:Bool { MenuExtras.authorized }
    func locations() async -> [MenuLocation] { await MenuExtras.locations() }
    func press(_ pin:ExtensionPin, completion:@escaping (Bool)->Void) {
        MenuExtras.press(pin,completion:completion)
    }
    func settle() async { try? await Task.sleep(nanoseconds:270_000_000) }
}

@MainActor
final class BarParking: NSObject {
    private let surface:BarSurface
    private var book:ReturnBook
    private let defaults:UserDefaults
    private let option = "BarBox.ShowSavedStatusItems"
    private var pins = Set<String>(), apps = Set<String>()
    private var owners = Set<String>()
    private var trusted = false
    private var started = false
    private var generation = 0
    private var opening = 0
    private var isQuitting = false
    private var quitReply:(()->Void)?
    private var moving = false
    private var deadline:TimeInterval = .infinity
    private var recheck:DispatchWorkItem?
    private(set) var busy = false
    private(set) var needsHelp = false
    private(set) var enabled:Bool
    var hasTargets:Bool { !pins.isEmpty || !apps.isEmpty || !book.spots.isEmpty }
    var manualPossible:Bool { surface.exists && !surface.folded && surface.authorized }
    var hintChanged:((Bool)->Void)?
    var hidden:Bool { surface.folded }

    convenience init(folder:NSStatusItem) {
        self.init(surface:StatusBoundary(folder))
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification,NSWorkspace.didTerminateApplicationNotification] {
            workspace.addObserver(self,selector:#selector(changed(_:)),name:name,object:nil)
        }
        workspace.addObserver(self,selector:#selector(resetScreen),name:NSWorkspace.didWakeNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(resetScreen),name:NSApplication.didChangeScreenParametersNotification,object:nil)
    }
    init(surface:BarSurface, defaults:UserDefaults = .standard) {
        self.surface = surface
        self.defaults = defaults
        self.book = ReturnBook(defaults)
        self.enabled = !defaults.bool(forKey:option)
        super.init()
        surface.manual = { [weak self] in self?.retry() }
    }
    func update(_ saved:[ExtensionPin], applications:[URL]? = nil) {
        guard !isQuitting else { return }
        let menus = saved.filter { $0.kind == .menu }
        let next = Set(menus.map(\.identity))
        let aliases = applications.map { Set($0.map { $0.standardizedFileURL.path }) } ?? apps
        let changed = next != pins || aliases != apps || !started || trusted != surface.authorized
        pins = next
        owners = Set(menus.map(\.owner))
        apps = aliases
        started = true
        if changed { retry() }
    }
    func checkAccess() {
        if trusted != surface.authorized { retry() }
    }
    func setEnabled(_ value:Bool) {
        guard !isQuitting else { return }
        enabled = value
        defaults.set(!value,forKey:option)
        if !value { surface.reveal() }
        retry()
    }
    @objc private func resetScreen() {
        if hasTargets || surface.exists { retry() }
    }
    @objc private func changed(_ note:Notification) {
        guard !isQuitting, enabled, hasTargets,
              let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        let path = app.bundleURL?.standardizedFileURL.path ?? app.executableURL?.path ?? ""
        let related = owners.contains(app.bundleIdentifier ?? "") ||
            apps.contains(where: { path == $0 || path.hasPrefix($0 + "/") })
        guard related || (surface.folded && note.name == NSWorkspace.didLaunchApplicationNotification) else { return }
        recheck?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.retry() }
        recheck = work
        DispatchQueue.main.asyncAfter(deadline:.now()+1.8,execute:work)
    }

    /// Coalesce rapid pin edits. Let an in-flight gesture finish its mouse-up
    /// before changing the layout again, including when termination was requested.
    func retry() {
        guard !isQuitting else { return }
        trusted = surface.authorized
        queueUpdate()
    }
    private func queueUpdate() {
        generation += 1
        guard !busy else { return }
        busy = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            while true {
                let ticket = self.generation
                if !self.isQuitting { await self.surface.settle() }
                if ticket == self.generation && self.opening == 0 { await self.apply(ticket) }
                if ticket == self.generation { break }
            }
            self.busy = false
            self.hintChanged?(self.needsHelp)
            if self.isQuitting { self.finishQuit() }
        }
    }

    /// Reveal the real anchor before asking it to open, then recheck the bar.
    /// Never click an extra to move it. Only an explicit user click calls press.
    func open(_ pin:ExtensionPin, completion:@escaping (Bool)->Void) {
        guard !isQuitting, opening == 0, surface.authorized else { completion(false); return }
        generation += 1
        let token = generation
        opening = token
        Task { @MainActor [self] in
            while self.moving { try? await Task.sleep(nanoseconds:30_000_000) }
            guard !self.isQuitting, self.opening == token else { return }
            if self.surface.folded { self.surface.reveal(); await self.surface.settle() }
            guard !self.isQuitting, self.opening == token else { return }
            self.surface.press(pin) { [weak self] ok in
                guard let self, !self.isQuitting, self.opening == token else { return }
                self.opening = 0
                let revision = self.generation
                completion(ok)
                // Keep the anchor in place while the user is in the menu.
                DispatchQueue.main.asyncAfter(deadline:.now()+(ok ? 7 : 0)) { [weak self] in
                    guard let self, self.generation == revision else { return }
                    self.retry()
                }
            }
        }
    }

    func prepareForQuit(_ reply:@escaping ()->Void) -> Bool {
        guard !isQuitting else { return quitReply != nil }
        isQuitting = true
        recheck?.cancel()
        opening = 0
        if book.spots.isEmpty && !moving {
            generation += 1
            surface.detach()
            return false
        }
        quitReply = reply
        deadline = ProcessInfo.processInfo.systemUptime + 12
        queueUpdate()
        DispatchQueue.main.asyncAfter(deadline:.now()+12) { [weak self] in
            self?.finishQuit()
        }
        return true
    }
    private func finishQuit() {
        guard let reply = quitReply else { return }
        if moving {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.1) { [weak self] in self?.finishQuit() }
            return
        }
        generation += 1
        surface.detach()
        quitReply = nil
        reply()
    }
    func detach() { surface.detach() }

    private func current(_ ticket:Int) -> Bool {
        generation == ticket && opening == 0 && surface.authorized && ProcessInfo.processInfo.systemUptime < deadline
    }
    private func slide(_ key:String, _ layout:BarLayout, to x:CGFloat) async -> Bool {
        guard layout.accepts(key,at:x) else { return false }
        moving = true
        defer { moving = false }
        return await surface.move(key,layout:layout,to:x)
    }
    private func apply(_ ticket:Int) async {
        let hiding = enabled && !isQuitting && (!pins.isEmpty || !apps.isEmpty)
        needsHelp = false
        guard surface.authorized, hiding || !book.spots.isEmpty else {
            surface.detach()
            needsHelp = hiding && !surface.authorized
            return
        }
        let wasFolded = surface.folded
        if wasFolded { surface.reveal(); await surface.settle() }
        guard current(ticket) else { return }
        var entries = await surface.locations()
        guard current(ticket) else { return }
        let requested = hiding ? MenuLocation.wanted(entries.filter{ !$0.fixed },pins:pins,apps:apps) : []
        guard !requested.isEmpty || !book.spots.isEmpty else {
            surface.detach()
            needsHelp = hiding && !pins.isEmpty
            return
        }
        if !surface.exists {
            surface.attach()
            await surface.settle()
            entries = await surface.locations()
        }
        guard current(ticket) else { return }
        guard var row = surface.layout(entries) else {
            surface.detach()
            needsHelp = hiding
            return
        }
        let eligible = hiding ? MenuLocation.wanted(entries.filter{ !$0.fixed },pins:pins,apps:apps) : []
        let wanted = requested.intersection(eligible)

        // Undo in reverse order. A previous target can be a neighbour of
        // another. On removal, unwind the whole chain before parking survivors.
        if book.spots.contains(where:{ !wanted.contains($0.key) }) {
            for original in book.spots.reversed() {
                guard current(ticket) else { return }
                if row.restored(original) { book.remove(original.key); continue }
                guard let x = row.returnX(original), row.find(original.key) != nil,
                      entries.contains(where:{$0.pin.identity == original.key && !$0.fixed}) else { continue }
                if await slide(original.key,row,to:x) {
                    entries = await surface.locations()
                    guard current(ticket) else { return }
                    guard let next = surface.layout(entries) else { surface.detach(); needsHelp = hiding; return }
                    row = next
                    if row.restored(original) { book.remove(original.key) }
                }
            }
        }
        guard current(ticket) else { return }
        guard hiding, !wanted.isEmpty else {
            surface.detach()
            needsHelp = hiding && !pins.isEmpty
            return
        }
        guard row.beforeEdge.isSubset(of:wanted) else { needsHelp = true; return }
        let order = row.slots.map(\.key).filter{ wanted.contains($0) }
        for key in order {
            guard current(ticket) else { return }
            if row.beforeEdge.contains(key) { continue }
            guard let icon = row.find(key), let original = row.spot(key),
                  row.beforeEdge.isSubset(of:wanted), row.find(BarSlot.folder) != nil,
                  entries.contains(where: { $0.pin.identity == key && !$0.fixed }) else { continue }
            // Record even a refused drag, so a subsequent manual ⌘-drag can
            // also be undone. Never replace the first recorded position.
            book.remember(original)
            let x = row.edge.minX - 3
            guard row.edge.minX - icon.frame.width >= row.safeMinX,
                  await slide(key,row,to:x) else { continue }
            entries = await surface.locations()
            guard current(ticket) else { return }
            guard let next = surface.layout(entries) else { surface.detach(); needsHelp = true; return }
            row = next
        }
        guard current(ticket) else { return }
        // Collapse only if every slot in the hidden segment has a unique,
        // known identity. A failed movement must not conceal a neighbour.
        let safe = MenuLocation.wanted(entries.filter{ !$0.fixed },pins:pins,apps:apps).intersection(wanted)
        if row.mayFold(safe) {
            surface.fold()
            await surface.settle()
            guard current(ticket) else {
                if !surface.authorized { surface.detach() }
                return
            }
            if !surface.verifyFold() { surface.reveal() }
        }
        needsHelp = !surface.folded || !wanted.isSubset(of:row.beforeEdge) || !pins.isSubset(of:wanted)
    }
}
#endif

