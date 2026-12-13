import AppKit
import SwiftUI
import Quartz

final class CommandItem: NSMenuItem {
    private var performCommand: () -> Void
    init(_ title:String, symbol name:String? = nil, shortcut:String = "", action:@escaping () -> Void) {
        performCommand = action
        super.init(title:title,action:#selector(runCommand),keyEquivalent:shortcut)
        target = self
        if let name { image = symbol(name,14) }
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func runCommand() { performCommand() }
}

@main
@MainActor
final class BarBox: NSObject, NSApplicationDelegate, NSWindowDelegate, NSCollectionViewDataSource,
                     NSCollectionViewDelegate, @preconcurrency NSSharingServicePickerDelegate {
    static func main() {
        let app = NSApplication.shared
        let controller = BarBox()
        app.setActivationPolicy(.accessory)
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }

    private var store: BoxStore!
    private var transfers: TransferQueue!
    private let watcher = DirectoryObserver()
    private lazy var preferences = Preferences()
    private lazy var status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    #if MENU_ACCESS
    private lazy var parking:BarParking = {
        let adapter = BarParking(folder:status)
        adapter.hintChanged = { [weak self] needsHelp in
            self?.statusTarget.toolTip = needsHelp ? L("Some icons are still visible. Right-click BarBox for options.") : "BarBox"
        }
        return adapter
    }()
    #endif
    private let statusTarget = StatusTarget(frame:.zero)
    private let panel = BoxPanel(contentRect:.init(x:0,y:0,width:730,height:378),
                                 styleMask:[.borderless],backing:.buffered,defer:false)
    private let glass = GlassHost(frame:.init(x:0,y:0,width:730,height:378))
    private let view = BoxView(frame:.init(x:0,y:0,width:730,height:368))
    private var settings: NSWindow?
    private var picker: NSSharingServicePicker?
    private var items: [Item] = []
    private var stack: [URL] = []
    private var index = 0
    private var folder: URL { stack[index] }
    private var isMaximized = false
    private var inModal = false
    private var dragging = false
    private var pullingApps = false
    private var springOpen: DispatchWorkItem?
    private var allowQuit = false
    private var outsideMonitor: Any?
    private var lastPrefs: (Bool, Int, Bool, Int)?
    private var selected: [Item] {
        view.collection.selectionIndexPaths.map(\.item).sorted().compactMap {
            items.indices.contains($0) ? items[$0] : nil
        }
    }

    func applicationDidFinishLaunching(_ notification:Notification) {
        do { store = try BoxStore.live() } catch {
            NSAlert(error:error).runModal()
            NSApp.terminate(nil)
            return
        }
        stack = [store.root]
        transfers = TransferQueue(store)
        configureWindow()
        configureBar()
        wireControls()
        applyPrefs()
        watch()
        refresh()
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey:"didOpenExtensions12") {
            defaults.set(true,forKey:"didOpenExtensions12")
            DispatchQueue.main.asyncAfter(deadline:.now()+0.20) { [weak self] in self?.show() }
        }
        NotificationCenter.default.addObserver(self,selector:#selector(position),
            name:NSApplication.didChangeScreenParametersNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector:#selector(screenChanged),
            name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
    }

    private func configureWindow() {
        panel.title = "BarBox"
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary,.ignoresCycle,.transient]
        panel.animationBehavior = .none
        panel.contentView = glass
        panel.delegate = self
        view.autoresizingMask = [.width,.height]
        glass.content.addSubview(view)
        view.collection.dataSource = self
        view.collection.delegate = self
        glass.localSource = view.collection
        statusTarget.localSource = view.collection
        panel.onKey = { [weak self] in self?.handle($0) ?? false }
        let menu = NSMenu()
        let item = NSMenuItem()
        let submenu = NSMenu()
        submenu.addItem(CommandItem(L("Settings")+"…", shortcut:","){ [weak self] in self?.showSettings() })
        submenu.addItem(.separator())
        submenu.addItem(CommandItem(L("Quit BarBox"),shortcut:"q") { [weak self] in self?.requestQuit() })
        item.submenu = submenu
        menu.addItem(item)
        NSApp.mainMenu = menu
    }

    private func configureBar() {
        status.autosaveName = "BarBox.main"
        guard let b = status.button else { return }
        let img = symbol("folder.fill.badge.plus",16,.medium) ?? symbol("folder.badge.plus",16,.medium)
        img?.isTemplate = true
        b.image = img
        b.imagePosition = .imageOnly
        b.setAccessibilityLabel("BarBox")
        b.target = self; b.action = #selector(toggle)
        let product = (Bundle.main.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String) ?? "BarBox"
        b.toolTip = product
        statusTarget.frame = b.bounds
        statusTarget.autoresizingMask = [.width,.height]
        statusTarget.toolTip = product
        b.addSubview(statusTarget)
        if let statusWindow = b.window {
            NotificationCenter.default.addObserver(self,selector:#selector(iconMoved(_:)),
                name:NSWindow.didMoveNotification,object:statusWindow)
        }
        statusTarget.click = { [weak self] right in
            if right { self?.popupMenu() } else { self?.toggle() }
        }
        statusTarget.pull = { [weak self] p, ended in self?.pullFromBar(p, ended:ended) }
        statusTarget.hover = { [weak self] active in
            guard let self else { return }
            self.status.button?.highlight(active || self.panel.isVisible)
            self.springOpen?.cancel()
            if active && !self.panel.isVisible {
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.status.button?.window?.frame.contains(NSEvent.mouseLocation) == true else { return }
                    self.show(takeFocus:false)
                }
                self.springOpen = work
                DispatchQueue.main.asyncAfter(deadline:.now()+0.40,execute:work)
            }
        }
    }

    private func pullFromBar(_ p:NSPoint, ended:Bool) {
        if !pullingApps {
            closeExtensions()
            if !panel.isVisible || !panel.isKeyWindow { show() }
            closePreview()
            view.showApps(true)
            pullingApps = true
        }
        let windowPoint = panel.convertPoint(fromScreen:p)
        let local = view.shelf.convert(windowPoint,from:nil)
        let url = view.shelf.trackPull(at:local,finished:ended)
        if ended {
            pullingApps = false
            let point = view.convert(windowPoint,from:nil)
            if let url, PullTarget.canDrop(point:point,content:view.scroll.frame) { addApp(url) }
        }
    }

    private func addApp(_ url:URL) {
        closePreview(); view.showApps(false)
        transfers.enqueue([.file(url)],folder:folder)
    }

    private func launchApp(_ url:URL) {
        let options = NSWorkspace.OpenConfiguration()
        options.activates = true
        NSWorkspace.shared.openApplication(at:url, configuration:options) { [weak self] _, error in
            DispatchQueue.main.async {
                if let error { self?.report(error) }
                else if self?.preferences.pinned == false { self?.hide() }
            }
        }
    }

    private func wireControls() {
        glass.accept = { [weak self] pb in
            guard let self else { return false }
            self.closeExtensions()
            self.closePreview()
            let success = self.transfers.accept(pb,folder:self.folder)
            if success { DispatchQueue.main.async { [weak self] in self?.view.showApps(false) } }
            return success
        }
        statusTarget.accept = { [weak self] pb in
            guard let self else { return false }
            return self.transfers.accept(pb,folder:self.store.root)
        }
        transfers.choose = { [weak self] in self?.conflict($0) ?? .stop }
        transfers.failure = { [weak self] in self?.report($0) }
        transfers.changed = { [weak self] in self?.updateStatus() }
        transfers.finished = { [weak self] dir, urls in
            guard let self else { return }
            if dir.path == self.folder.path && !urls.isEmpty {
                self.closePreview()
                self.refresh(select:Set(urls.map(\.path)))
                if let path = self.view.collection.selectionIndexPaths.first {
                    self.view.collection.scrollToItems(at:[path],scrollPosition:.nearestHorizontalEdge)
                }
            }
            if !self.panel.isVisible && !urls.isEmpty {
                self.status.button?.highlight(true)
                DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { [weak self] in
                    self?.status.button?.highlight(self?.panel.isVisible ?? false)
                }
            }
        }
        for b in [view.lights.close,view.lights.collapse] { b.target = self; b.action = #selector(hide) }
        view.lights.zoom.target = self; view.lights.zoom.action = #selector(zoom)
        view.root.target = self; view.root.action = #selector(home)
        view.add.handler = { [weak self] in self?.plusMenu() }
        view.add.toolTip = L("Add")
        view.add.setAccessibilityLabel(L("Add"))
        view.band.edit = { [weak self] in self?.chooseExtensions() }
        view.band.open = { [weak self] pin in self?.openExtension(pin) }
        view.band.changed = { [weak self] in
            guard let self else { return }
            self.view.extensionPicker.updateSelection()
            #if MENU_ACCESS
            self.parking.update(self.view.band.store.pins)
            #endif
        }
        view.extensionPicker.close = { [weak self] in self?.closeExtensions() }
        view.extensionPicker.authorize = { [weak self] in self?.askForMenus() }
        view.shelf.browse = { [weak self] in self?.add(applications:true) }
        view.shelf.onAdd = { [weak self] in self?.addApp($0) }
        view.shelf.onOpen = { [weak self] in self?.launchApp($0) }
        view.share.handler = { [weak self] in self?.share() }
        view.back.handler = { [weak self] in self?.travel(-1) }
        view.forward.handler = { [weak self] in self?.travel(1) }
        view.prefs.handler = { [weak self] in self?.showSettings() }
        view.pin.handler = { [weak self] in self?.preferences.pinned.toggle() }
        view.previewClose.handler = { [weak self] in self?.closePreview() }
        view.empty.add = { [weak self] in self?.add() }
        view.didChangeMode = { [weak self] in self?.display($0) }
        view.collection.onOpen = { [weak self] in self?.openSelection() }
        view.collection.onSelect = { [weak self] in self?.updateStatus() }
        view.collection.menuForSelection = { [weak self] in self?.contextMenu() }
        preferences.changed = { [weak self] in self?.applyPrefs() }
        preferences.global = { [weak self] n in
            guard let self, !self.inModal, self.panel.attachedSheet == nil else { return }
            if n == 0 { self.toggle() } else { self.zoom() }
        }
    }

    private func plusMenu() {
        if !view.shelf.isHidden { view.showApps(false); return }
        if !view.extensionPicker.isHidden { closeExtensions(); return }
        let menu = NSMenu()
        menu.addItem(CommandItem(L("Add extensions…"),symbol:"menubar.rectangle") { [weak self] in
            self?.chooseExtensions()
        })
        menu.addItem(.separator())
        menu.addItem(CommandItem(L("Open apps"),symbol:"square.grid.2x2") { [weak self] in
            self?.closePreview(); self?.view.showApps(true)
        })
        menu.addItem(CommandItem(L("Choose app…"),symbol:"app.badge.plus") { [weak self] in self?.add(applications:true) })
        menu.addItem(CommandItem(L("Add files or folders")+"…",symbol:"folder.badge.plus",shortcut:"o") { [weak self] in self?.add() })
        menu.popUp(positioning:nil,at:NSPoint(x:-154,y:-5),in:view.add)
    }

    private func chooseExtensions() {
        if !view.extensionPicker.isHidden { closeExtensions(); return }
        closePreview()
        view.showApps(false)
        view.extensionPicker.present(view.band)
        view.heading.stringValue = L("Extensions")
        view.modes.isHidden = true
        view.add.marked = true
        view.add.image = symbol("xmark.circle",17,.medium)
        view.add.toolTip = L("Close"); view.add.setAccessibilityLabel(view.add.toolTip)
        view.back.isEnabled = false; view.forward.isEnabled = false
        panel.makeFirstResponder(panel)
        updateStatus()
        view.layoutSubtreeIfNeeded()
    }
    private func closeExtensions() {
        guard !view.extensionPicker.isHidden else { return }
        view.extensionPicker.dismiss()
        view.heading.stringValue = view.folderTitle
        view.modes.isHidden = false
        view.add.marked = false
        view.add.image = symbol("plus.circle",17,.medium)
        view.add.toolTip = L("Add"); view.add.setAccessibilityLabel(view.add.toolTip)
        view.back.isEnabled = index > 0
        view.forward.isEnabled = index+1 < stack.count
        updateStatus()
        panel.makeFirstResponder(view.collection)
    }
    private func askForMenus() {
        guard MenuExtras.supported else { return }
        if MenuExtras.authorized { view.extensionPicker.refreshIfAuthorized(); return }
        let a = NSAlert()
        a.messageText = L("Connect menu bar items")
        a.informativeText = L("BarBox can find and open menus, move saved icons temporarily and restore their order on quit. You can turn off hiding by right-clicking BarBox.")
        a.addButton(withTitle:L("Allow access…"))
        a.addButton(withTitle:L("Cancel")).keyEquivalent = "\u{1b}"
        if run(a) == .alertFirstButtonReturn {
            MenuExtras.requestAccess()
        }
    }
    func applicationDidBecomeActive(_ notification:Notification) {
        view.extensionPicker.refreshIfAuthorized()
        #if MENU_ACCESS
        if !stack.isEmpty { parking.checkAccess() }
        #endif
    }

    private func invokeMenu(_ pin:ExtensionPin, completion:@escaping (Bool)->Void) {
        #if MENU_ACCESS
        parking.open(pin,completion:completion)
        #else
        MenuExtras.press(pin,completion:completion)
        #endif
    }

    private func openExtension(_ pin:ExtensionPin) {
        if pin.kind == .settings {
            guard let url = pin.url,NSWorkspace.shared.open(url) else {
                report(StoreProblem(L("Could not open") + " “" + pin.name + "”"))
                return
            }
            if !preferences.pinned { hide() }
            return
        }
        guard MenuExtras.authorized else { askForMenus(); return }
        if !preferences.pinned { hide() }
        invokeMenu(pin) { [weak self] ok in
            guard let self, !ok else { return }
            self.show()
            self.report(StoreProblem(L("This menu is unavailable. Open its app or add the item again.")))
        }
    }

    private func applyPrefs() {
        let p = preferences
        let old = lastPrefs
        lastPrefs = (p.solid,p.size,p.extensions,p.appearance)
        panel.appearance = p.theme
        settings?.appearance = p.theme
        view.pin.marked = p.pinned
        view.pin.image = symbol(p.pinned ? "pin.fill" : "pin",13,.medium)
        view.pin.setAccessibilityValue(p.pinned)
        if old?.0 != p.solid || old?.3 != p.appearance {
            glass.replaceMaterial(solid:p.solid)
            glass.needsLayout = true
            panel.invalidateShadow()
        }
        if old?.1 != p.size { isMaximized = false; position() }
        if old?.2 != p.extensions { display(p.grid) }
    }

    @objc private func iconMoved(_ notification:Notification) {
        if panel.isVisible && !pullingApps && !dragging { position() }
    }

    @objc private func position() {
        guard let screen = status.button?.window?.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        var size = preferences.windowSize.dimensions
        size.height += GlassHost.pad + BandLayout.bandHeight
        let placement = Placement(screen:screen.frame, available:screen.visibleFrame,
                                  bar:status.button?.window?.frame ?? .zero,preferred:size,
                                  maximized:isMaximized,thickness:NSStatusBar.system.thickness)
        glass.arrow = placement.arrow
        if panel.frame != placement.frame { panel.setFrame(placement.frame,display:true) }
        glass.layoutSubtreeIfNeeded()
        view.frame = glass.content.bounds
        view.layoutSubtreeIfNeeded()
        panel.invalidateShadow()
    }
    @objc private func screenChanged() {
        if panel.isVisible && !preferences.pinned && !inModal { hide() }
        else { position() }
    }
    private func show(takeFocus:Bool = true) {
        guard !inModal else { return }
        position()
        refresh()
        if takeFocus {
            if #available(macOS 14.0,*) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps:true) }
        }
        let animate = !panel.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.alphaValue = animate ? 0.1 : 1
        if takeFocus { panel.makeKeyAndOrderFront(nil); panel.makeFirstResponder(view.collection) }
        else { panel.orderFrontRegardless() }
        if animate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.13
                panel.animator().alphaValue = 1
            }
        }
        status.button?.highlight(true)
        // The system can reflow menu extras as the new app becomes active.
        for delay in [0.07,0.35] {
            DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak self] in
                guard let self, self.panel.isVisible, !self.pullingApps, !self.dragging else { return }
                self.position()
            }
        }
        if outsideMonitor == nil {
            outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]) {
                [weak self] _ in self?.dismissOutside()
            }
        }
    }
    private func dismissOutside() {
        guard panel.isVisible,!preferences.pinned,!inModal,!dragging,panel.attachedSheet == nil,
              picker == nil, !panel.frame.contains(NSEvent.mouseLocation),
              status.button?.window?.frame.contains(NSEvent.mouseLocation) != true else { return }
        hide()
    }
    func applicationDidResignActive(_ notification:Notification) {
        if preferences.recording != nil { preferences.stopRecording() }
        if !preferences.pinned && !inModal && !dragging && panel.attachedSheet == nil && picker == nil { hide() }
    }
    func windowDidResignKey(_ notification:Notification) {
        if let w = notification.object as? NSWindow, w === settings, preferences.recording != nil {
            preferences.stopRecording()
        }
    }
    func windowWillClose(_ notification:Notification) {
        if let w = notification.object as? NSWindow, w === settings {
            preferences.stopRecording()
            if panel.isVisible { panel.makeKeyAndOrderFront(nil) }
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication, hasVisibleWindows flag:Bool) -> Bool {
        show(); return false
    }
    @objc private func hide() {
        guard panel.attachedSheet == nil && !inModal else { return }
        if let monitor = outsideMonitor { NSEvent.removeMonitor(monitor); outsideMonitor = nil }
        closeExtensions()
        if panel.isVisible { panel.orderOut(nil) }
        pullingApps = false
        view.showApps(false)
        status.button?.highlight(false)
        closePreview()
    }
    @objc private func toggle() { if panel.isVisible { hide() } else { show() } }
    @objc private func zoom() {
        isMaximized.toggle()
        if panel.isVisible { position() } else { show() }
    }

    private func showSettings() {
        if settings == nil {
            let v = PreferencesView(prefs:preferences) { [weak self] in
                guard let self else { return }
                NSWorkspace.shared.open(self.store.root)
            }
            let w = NSWindow(contentViewController:NSHostingController(rootView:v))
            w.title = "BarBox · " + L("Settings")
            w.styleMask = [.titled,.closable,.miniaturizable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.level = .floating
            w.center()
            settings = w
        }
        preferences.refreshLogin()
        settings?.appearance = preferences.theme
        if #available(macOS 14.0,*) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps:true) }
        settings?.makeKeyAndOrderFront(nil)
    }

    private func popupMenu() {
        let menu = NSMenu()
        menu.addItem(CommandItem(panel.isVisible ? L("Hide") : L("Open"),symbol:"folder") { [weak self] in self?.toggle() })
        menu.addItem(CommandItem(L("Add extensions…"),symbol:"menubar.rectangle") { [weak self] in
            self?.show(); self?.chooseExtensions()
        })
        menu.addItem(CommandItem(L("Add files or folders")+"…",symbol:"plus.circle") { [weak self] in
            self?.show(); self?.add()
        })
        menu.addItem(CommandItem(L("Show in Finder"),symbol:"folder.badge.gearshape") { [weak self] in
            guard let self else { return }; NSWorkspace.shared.open(self.store.root)
        })
        menu.addItem(.separator())
        let pin = CommandItem(L("Keep the box open"),symbol:"pin") { [weak self] in self?.preferences.pinned.toggle() }
        pin.state = preferences.pinned ? .on : .off
        menu.addItem(pin)
        #if MENU_ACCESS
        menu.addItem(.separator())
        let manage = CommandItem(L("Hide saved icons"),symbol:"menubar.arrow.up.rectangle") { [weak self] in
            guard let self else { return }
            self.parking.setEnabled(!self.parking.enabled)
        }
        manage.state = parking.enabled ? .on : .off
        menu.addItem(manage)
        if parking.enabled && parking.hasTargets {
            if parking.needsHelp {
                let info = NSMenuItem(title:parking.manualPossible
                    ? L("⌘-drag the icon left of the divider. Click the divider.")
                    : L("Some icons cannot be moved."),action:nil,keyEquivalent:"")
                info.isEnabled = false
                menu.addItem(info)
            }
            menu.addItem(CommandItem(L("Retry hiding icons"),symbol:"arrow.clockwise") { [weak self] in
                guard let self else { return }
                if MenuExtras.authorized { self.parking.retry() }
                else { self.askForMenus() }
            })
        }
        menu.addItem(.separator())
        #endif
        menu.addItem(CommandItem(L("Settings")+"…",symbol:"gearshape",shortcut:",") { [weak self] in self?.showSettings() })
        menu.addItem(.separator())
        menu.addItem(CommandItem(L("Quit BarBox"),shortcut:"q") { [weak self] in self?.requestQuit() })
        menu.popUp(positioning:nil,at:.init(x:0,y:statusTarget.bounds.minY-3),in:statusTarget)
        status.button?.highlight(panel.isVisible)
    }

    private func watch() {
        watcher.watch(folder) { [weak self] in
            guard let self, !self.dragging, !self.inModal else { return }
            self.refresh()
        }
    }
    private func refresh(select: Set<String>? = nil) {
        let keep = select ?? Set(selected.map { $0.url.path })
        if !store.valid(folder) {
            do {
                store = try BoxStore.live()
                stack = [store.root]; index = 0; watch()
            } catch { report(error); return }
        }
        do { items = try store.contents(folder) } catch { report(error); return }
        let atHome = folder.path == store.root.path
        #if MENU_ACCESS
        if atHome { parking.update(view.band.store.pins,applications:items.compactMap { $0.application }) }
        #endif
        view.folderTitle = atHome ? L("Box") : folder.lastPathComponent
        view.empty.title.stringValue = atHome ? L("Box is empty") : L("Folder is empty")
        view.trail.stringValue = atHome ? "" : "›  " + folder.pathComponents.dropFirst(store.root.pathComponents.count).joined(separator:"  ›  ")
        view.trail.toolTip = view.trail.stringValue
        view.back.isEnabled = index > 0
        view.forward.isEnabled = index+1 < stack.count
        view.collection.reloadData()
        view.collection.selectionIndexPaths = Set(items.enumerated().compactMap {
            keep.contains($0.element.url.path) ? IndexPath(item:$0.offset,section:0) : nil
        })
        if view.preview != nil && selected.isEmpty { closePreview() }
        if view.preview == nil && view.extensionPicker.isHidden { view.heading.stringValue = view.folderTitle }
        if !view.extensionPicker.isHidden { view.back.isEnabled = false; view.forward.isEnabled = false }
        updateStatus()
    }
    private func updateStatus() {
        let n = view.collection.selectionIndexPaths.count
        let picking = !view.extensionPicker.isHidden
        view.share.isEnabled = n > 0 && !picking
        view.empty.isHidden = !items.isEmpty || view.preview != nil || picking
        view.scroll.isHidden = items.isEmpty || view.preview != nil || picking
        view.counter.stringValue = n > 0 ? "\(n) / \(localizedCount(items.count))" : localizedCount(items.count)
        if transfers.busy { view.progress.startAnimation(nil) } else { view.progress.stopAnimation(nil) }
        view.needsLayout = true
    }
    private func display(_ grid: Bool) {
        let selected = view.collection.selectionIndexPaths
        preferences.grid = grid
        view.display(grid:grid)
        view.collection.reloadData()
        view.collection.selectionIndexPaths = selected
        if let first = selected.first { view.collection.scrollToItems(at:[first],scrollPosition:.nearestHorizontalEdge) }
        panel.makeFirstResponder(view.collection)
        updateStatus()
    }
    @objc private func home() { closeExtensions(); go(store.root) }
    private func go(_ url: URL) {
        closePreview()
        guard url.path != folder.path, store.valid(url) else { return }
        stack = Array(stack.prefix(index+1)) + [url]
        index += 1
        watch(); refresh(select:[])
        view.scroll.contentView.scroll(to:.zero)
        view.scroll.reflectScrolledClipView(view.scroll.contentView)
    }
    private func travel(_ delta: Int) {
        closePreview()
        let new = index + delta
        guard stack.indices.contains(new) else { return }
        index = new
        watch(); refresh(select:[])
        view.scroll.contentView.scroll(to:.zero)
    }

    private func openSelection() {
        let chosen = selected
        if let one = chosen.first, chosen.count == 1, one.folder { go(one.url); return }
        guard !chosen.isEmpty else { return }
        closePreview()
        for item in chosen {
            if item.link { report(StoreProblem(L("Unsafe path"))); continue }
            if let app = item.application { launchApp(app); continue }
            if !NSWorkspace.shared.open(item.url) { report(StoreProblem(L("Could not open") + " “" + item.name + "”")) }
        }
        if !preferences.pinned { hide() }
    }
    private func closePreview() {
        guard view.preview != nil else { return }
        view.hidePreview()
        updateStatus()
        panel.makeFirstResponder(view.collection)
    }
    private func quickLook() {
        if view.preview != nil { closePreview(); return }
        view.showApps(false)
        if let item = selected.first, !item.link { view.showPreview(item) } else { NSSound.beep() }
    }

    private func add(applications:Bool = false) {
        guard panel.attachedSheet == nil else { return }
        let dialog = NSOpenPanel()
        if applications { dialog.directoryURL = URL(fileURLWithPath:"/Applications",isDirectory:true) }
        dialog.treatsFilePackagesAsDirectories = false
        dialog.canChooseDirectories = true
        dialog.canChooseFiles = true
        dialog.allowsMultipleSelection = true
        dialog.resolvesAliases = true
        dialog.prompt = L("Add")
        dialog.canCreateDirectories = false
        let target = folder
        dialog.beginSheetModal(for:panel) { [weak self] answer in
            if answer == .OK {
                self?.closePreview()
                self?.view.showApps(false)
                self?.transfers.enqueue(dialog.urls.map(Payload.file),folder:target)
            }
        }
    }
    private func paste() {
        closePreview()
        if !transfers.accept(.general,folder:folder) {
            report(StoreProblem(L("Copy a file, image, link or text first.")))
        }
    }
    private func copySelection() {
        let urls = selected.map { $0.url as NSURL }
        guard !urls.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents(); pb.writeObjects(urls)
    }
    private func trash() {
        let old = selected
        guard !old.isEmpty else { return }
        closePreview()
        for item in old {
            do { try store.discard(item.url) } catch { report(error); break }
        }
        refresh(select:[])
    }
    private func share() {
        let urls = selected.map(\.url)
        guard !urls.isEmpty else { return }
        let share = NSSharingServicePicker(items:urls)
        picker = share; share.delegate = self
        share.show(relativeTo:view.share.bounds,of:view.share,preferredEdge:.minY)
    }
    func sharingServicePicker(_ sharingServicePicker:NSSharingServicePicker, didChoose service:NSSharingService?) {
        picker = nil
    }
    private func info() {
        guard let item = selected.first else { return }
        let values = try? item.url.resourceValues(forKeys:[.fileSizeKey,.contentTypeKey,.contentModificationDateKey,.creationDateKey])
        var lines: [String] = []
        if let s = values?.contentType?.localizedDescription { lines.append(s) }
        if let bytes = values?.fileSize, !item.folder {
            lines.append(ByteCountFormatter.string(fromByteCount:Int64(bytes),countStyle:.file))
        }
        lines.append(L("Added") + "  " + item.added.formatted())
        if let date = values?.contentModificationDate { lines.append(L("Modified") + "  " + date.formatted()) }
        lines.append("BarBox  ›  " + item.url.pathComponents.dropFirst(store.root.pathComponents.count).joined(separator:"  ›  "))
        let alert = NSAlert()
        alert.icon = NSWorkspace.shared.icon(forFile:item.url.path)
        alert.messageText = item.name
        alert.informativeText = lines.joined(separator:"\n")
        alert.addButton(withTitle:L("Close"))
        alert.addButton(withTitle:L("Show in Finder"))
        if run(alert) == .alertSecondButtonReturn { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
    }
    private func contextMenu() -> NSMenu {
        let m = NSMenu()
        if !selected.isEmpty {
            m.addItem(CommandItem(L("Open"),symbol:"arrow.up.forward.app") { [weak self] in self?.openSelection() })
            m.addItem(CommandItem(L("Quick Look"),symbol:"eye",action:{ [weak self] in self?.quickLook() }))
            m.addItem(CommandItem(L("Get Info"),symbol:"info.circle",shortcut:"i") { [weak self] in self?.info() })
            m.addItem(CommandItem(L("Show in Finder"),symbol:"folder") { [weak self] in
                guard let self else { return }
                NSWorkspace.shared.activateFileViewerSelecting(self.selected.map(\.url))
            })
            m.addItem(.separator())
            m.addItem(CommandItem(L("Share"),symbol:"square.and.arrow.up") { [weak self] in self?.share() })
            m.addItem(CommandItem(L("Copy"),symbol:"doc.on.doc",shortcut:"c") { [weak self] in self?.copySelection() })
            m.addItem(CommandItem(L("Move to Trash"),symbol:"trash",shortcut:"\u{8}") { [weak self] in self?.trash() })
        } else {
            m.addItem(CommandItem(L("Add files or folders")+"…",symbol:"plus.circle",shortcut:"o") { [weak self] in self?.add() })
            m.addItem(CommandItem(L("Paste"),symbol:"doc.on.clipboard",shortcut:"v") { [weak self] in self?.paste() })
            m.addItem(CommandItem(L("Settings")+"…",symbol:"gearshape",shortcut:",") { [weak self] in self?.showSettings() })
        }
        return m
    }

    private func run(_ alert:NSAlert) -> NSApplication.ModalResponse {
        let previous = inModal
        inModal = true
        defer { inModal = previous }
        if #available(macOS 14.0,*) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps:true) }
        alert.window.level = .modalPanel
        return alert.runModal()
    }
    private func conflict(_ name:String) -> Decision {
        let a = NSAlert()
        a.messageText = String(format:L("“%@” already exists."),name)
        a.informativeText = L("Replacing sends the previous copy to the Trash.")
        a.addButton(withTitle:L("Keep both"))
        a.addButton(withTitle:L("Replace")).hasDestructiveAction = true
        a.addButton(withTitle:L("Skip"))
        a.addButton(withTitle:L("Stop")).keyEquivalent = "\u{1b}"
        switch run(a) {
        case .alertFirstButtonReturn:return .both
        case .alertSecondButtonReturn:return .replace
        case .alertThirdButtonReturn:return .skip
        default:return .stop
        }
    }
    private func report(_ error: Error) {
        let a = NSAlert()
        a.messageText = "BarBox"; a.informativeText = error.localizedDescription
        a.addButton(withTitle:L("Close"))
        _ = run(a)
    }

    private func requestQuit() {
        #if MENU_ACCESS
        // Start restoration in the ordinary event loop for all in-app exits.
        if !stack.isEmpty && transfers?.busy != true && parking.prepareForQuit({ NSApp.terminate(nil) }) { return }
        #endif
        NSApp.terminate(nil)
    }

    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        if let transfers = self.transfers, transfers.busy && !allowQuit {
            let a = NSAlert()
            a.messageText = L("Files are still being copied.")
            a.addButton(withTitle:L("Wait"))
            a.addButton(withTitle:L("Quit BarBox"))
            guard run(a) == .alertSecondButtonReturn else { return .terminateCancel }
            allowQuit = true
        }
        #if MENU_ACCESS
        if !stack.isEmpty && parking.prepareForQuit({ sender.reply(toApplicationShouldTerminate:true) }) {
            return .terminateLater
        }
        #endif
        return .terminateNow
    }

    #if MENU_ACCESS
    func applicationWillTerminate(_ notification:Notification) {
        if !stack.isEmpty { parking.detach() }
    }
    #endif

    private func handle(_ event:NSEvent) -> Bool {
        guard !inModal && !event.modifierFlags.contains(.control) else { return false }
        let cmd = event.modifierFlags.contains(.command)
        let key = event.charactersIgnoringModifiers?.lowercased()
        if !view.extensionPicker.isHidden {
            if event.keyCode == 53 { closeExtensions(); return true }
            if cmd && key == "o" { closeExtensions(); add(); return true }
            if cmd && (key == "w" || key == "q" || key == ",") { /* window commands stay available */ }
            else { return false }
        }
        if cmd {
            if event.isARepeat { return true }
            switch event.keyCode {
            case 51,117: trash(); return true
            case 126: if folder != store.root { go(folder.deletingLastPathComponent()) }; return true
            case 125: openSelection(); return true
            default: break
            }
            switch key {
            case "v":paste()
            case "c":copySelection()
            case "a":
                closePreview()
                view.collection.selectionIndexPaths = Set(items.indices.map { IndexPath(item:$0,section:0) })
                updateStatus()
            case "i":info()
            case "r":refresh()
            case "o":add()
            case "w":hide()
            case ",":showSettings()
            case "1":closePreview(); display(true)
            case "2":closePreview(); display(false)
            case "[":travel(-1)
            case "]":travel(1)
            case "q":requestQuit()
            default:return false
            }
            return true
        }
        switch event.keyCode {
        case 53:
            if view.preview != nil { closePreview() }
            else if !view.shelf.isHidden { view.showApps(false) }
            else { hide() }
        case 49: if !event.isARepeat { quickLook() }
        case 36,76:if !event.isARepeat { openSelection() }
        case 123,124,125,126:
            guard !items.isEmpty else { return true }
            let d = event.keyCode == 123 ? -1 : event.keyCode == 124 ? 1 :
                event.keyCode == 125 ? view.columns : -view.columns
            let current = view.collection.selectionIndexPaths.map(\.item)
            let base = d > 0 ? current.max() : current.min()
            let next = min(items.count-1,max(0,base.map { $0 + d } ?? 0))
            let path = IndexPath(item:next,section:0)
            var indexes: Set<IndexPath> = [path]
            if event.modifierFlags.contains(.shift),let base,view.preview == nil {
                indexes = view.collection.selectionIndexPaths.union((min(next,base)...max(next,base)).map {
                    IndexPath(item:$0,section:0)
                })
            }
            view.collection.selectionIndexPaths = indexes
            view.collection.scrollToItems(at:[path],scrollPosition:.nearestHorizontalEdge)
            if view.preview != nil && !items[next].link { view.showPreview(items[next]) }
            updateStatus()
        default:return false
        }
        return true
    }

    func collectionView(_ collectionView:NSCollectionView,numberOfItemsInSection section:Int) -> Int { items.count }
    func collectionView(_ collectionView:NSCollectionView,itemForRepresentedObjectAt path:IndexPath) -> NSCollectionViewItem {
        let cell = collectionView.makeItem(withIdentifier:BoxCell.id, for:path) as! BoxCell
        cell.configure(items[path.item],grid:preferences.grid,extensions:preferences.extensions)
        return cell
    }
    func collectionView(_ collectionView:NSCollectionView,didSelectItemsAt paths:Set<IndexPath>) { updateStatus() }
    func collectionView(_ collectionView:NSCollectionView,didDeselectItemsAt paths:Set<IndexPath>) { updateStatus() }
    func collectionView(_ collectionView:NSCollectionView,pasteboardWriterForItemAt path:IndexPath) -> NSPasteboardWriting? {
        items[path.item].url as NSURL
    }
    func collectionView(_ collectionView:NSCollectionView,canDragItemsAt paths:Set<IndexPath>,with event:NSEvent) -> Bool {
        !paths.isEmpty
    }
    func collectionView(_ collectionView:NSCollectionView,draggingSession session:NSDraggingSession,
                        willBeginAt screenPoint:NSPoint,forItemsAt paths:Set<IndexPath>) { dragging = true }
    func collectionView(_ collectionView:NSCollectionView,draggingSession session:NSDraggingSession,
                        endedAt screenPoint:NSPoint,dragOperation operation:NSDragOperation) {
        dragging = false
        refresh()
        if !operation.isEmpty && !preferences.pinned && !panel.frame.contains(screenPoint) { hide() }
    }
}

