import AppKit

private let pinType = NSPasteboard.PasteboardType("dev.icryeasily.barbox.menu-pin")

private func iconForPin(_ pin:ExtensionPin, size:CGFloat = 18) -> NSImage? {
    if pin.kind == .menu && pin.icon == "app",
       let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:pin.owner) {
        return NSWorkspace.shared.icon(forFile:url.path)
    }
    return symbol(pin.icon,size,.medium) ?? symbol("menubar.rectangle",size,.medium)
}

/// A full-width chooser row and an icon-only favourite use the same local drag source.
private final class PinTile: NSView, NSDraggingSource {
    let pin:ExtensionPin
    let compact:Bool
    private let image = NSImageView()
    private let name = label("",13,.medium)
    private let check = NSImageView()
    private var tracking:NSTrackingArea?
    private var origin:NSPoint?
    private var moved = false
    private var hovered = false { didSet { needsDisplay = true } }
    var choose:((ExtensionPin)->Void)?
    var context:((ExtensionPin)->NSMenu?)?
    var selected = false {
        didSet {
            check.image = symbol(selected ? "checkmark.circle.fill":"plus.circle",15,.medium)
            check.contentTintColor = selected ? .controlAccentColor : .secondaryLabelColor
            setAccessibilityValue(selected ? L("Added") : L("Add"))
            needsDisplay = true
        }
    }
    init(pin:ExtensionPin,compact:Bool) {
        self.pin = pin
        self.compact = compact
        super.init(frame:NSRect(x:0,y:0,width:compact ? 40 : 230,height:40))
        image.image = iconForPin(pin)
        if image.image?.isTemplate == true { image.contentTintColor = .labelColor }
        image.imageScaling = pin.icon == "app" ? .scaleProportionallyUpOrDown : .scaleProportionallyDown
        name.stringValue = pin.name
        name.lineBreakMode = .byTruncatingTail
        addSubview(image)
        if !compact { addSubview(name); addSubview(check) }
        let hint = pin.kind == .settings ? L("Open System Settings") : L("Open menu")
        toolTip = pin.name + " · " + (compact ? hint : L("Click or drag up"))
        setAccessibilityElement(true); setAccessibilityRole(.button)
        setAccessibilityLabel(pin.name); setAccessibilityHelp(toolTip)
    }
    required init?(coder:NSCoder){fatalError()}
    override func hitTest(_ point:NSPoint) -> NSView? {
        guard !isHidden && frame.contains(point) else { return nil }
        return self
    }
    override func accessibilityPerformPress() -> Bool { choose?(pin); return true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect:.zero,options:[.activeAlways,.inVisibleRect,.mouseEnteredAndExited],owner:self,userInfo:nil)
        addTrackingArea(area); tracking = area
    }
    override func mouseEntered(with event:NSEvent) { hovered = true }
    override func mouseExited(with event:NSEvent) { hovered = false }
    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        image.frame = NSRect(x:compact ? (w-26)/2 : 7,y:(h-26)/2,width:26,height:26)
        if !compact {
            name.frame = NSRect(x:39,y:(h-18)/2,width:max(1,w-76),height:18)
            check.frame = NSRect(x:w-29,y:(h-20)/2,width:20,height:20)
        }
    }
    override func draw(_ dirtyRect:NSRect) {
        let path = NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:compact ? 13:10,yRadius:compact ? 13:10)
        let active = hovered || origin != nil
        let color = selected && !compact ? NSColor.controlAccentColor : NSColor.labelColor
        color.withAlphaComponent(active ? 0.125 : (selected ? 0.085 : (compact ? 0.057:0.035))).setFill()
        path.fill()
        NSColor.labelColor.withAlphaComponent(active ? 0.14:0.065).setStroke()
        path.lineWidth = 0.6
        path.stroke()
    }
    override func menu(for event:NSEvent) -> NSMenu? { context?(pin) }
    override func mouseDown(with event:NSEvent) {
        origin = event.locationInWindow
        moved = false; needsDisplay = true
    }
    override func mouseDragged(with event:NSEvent) {
        guard let origin,!moved,hypot(event.locationInWindow.x-origin.x,event.locationInWindow.y-origin.y) > 3 else { return }
        moved = true
        let value = NSPasteboardItem()
        value.setString(pin.identity,forType:pinType)
        let drag = NSDraggingItem(pasteboardWriter:value)
        let p = convert(event.locationInWindow,from:nil)
        drag.setDraggingFrame(NSRect(x:p.x-16,y:p.y-16,width:32,height:32),contents:image.image)
        let session = beginDraggingSession(with:[drag],event:event,source:self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }
    override func mouseUp(with event:NSEvent) {
        defer { origin = nil; needsDisplay = true }
        guard origin != nil,!moved,bounds.contains(convert(event.locationInWindow,from:nil)) else { return }
        choose?(pin)
    }
    func draggingSession(_ session:NSDraggingSession,sourceOperationMaskFor context:NSDraggingContext)->NSDragOperation {
        if context != .withinApplication { return [] }
        return compact ? .move : .copy
    }
    func draggingSession(_ session:NSDraggingSession,endedAt screenPoint:NSPoint,operation:NSDragOperation) {
        origin = nil; hovered = false; needsDisplay = true
    }
}

private final class PinStripCanvas:NSView {
    override var isFlipped: Bool { true }
}

final class ExtensionBand: NSView {
    private let caption = label(L("Extensions"),12,.medium,.secondaryLabelColor)
    private let plus = ActionButton("plus",help:L("Add extensions…"),points:13)
    private let empty = NSButton()
    private let divider = NSBox()
    private let scroll = NSScrollView()
    private let strip = PinStripCanvas()
    private let cursor = NSView()
    private var cards:[PinTile] = []
    private var destination:Int?
    let store = ExtensionStore()
    var edit:()->Void = {}
    var open:((ExtensionPin)->Void)?
    var changed:()->Void = {}

    override init(frame:NSRect) {
        super.init(frame:frame)
        scroll.borderType = .noBorder; scroll.drawsBackground = false
        scroll.hasHorizontalScroller = true; scroll.hasVerticalScroller = false
        scroll.autohidesScrollers = true; scroll.scrollerStyle = .overlay
        scroll.contentView.drawsBackground = false; scroll.documentView = strip
        scroll.automaticallyAdjustsContentInsets = false
        divider.boxType = .separator
        plus.handler = { [weak self] in self?.edit() }
        empty.isBordered = false
        empty.image = symbol("plus.circle",14,.medium)
        empty.imagePosition = .imageLeading
        empty.title = " " + L("Add extensions…")
        empty.font = .systemFont(ofSize:13,weight:.medium)
        empty.target = self; empty.action = #selector(addExtensions)
        empty.contentTintColor = .controlAccentColor
        empty.setAccessibilityLabel(L("Add extensions…"))
        cursor.wantsLayer = true; cursor.layer?.cornerRadius = 1.5
        cursor.isHidden = true
        [caption,scroll,empty,plus,divider,cursor].forEach { addSubview($0) }
        registerForDraggedTypes([pinType])
        setAccessibilityLabel(L("Extensions"))
        rebuild()
    }
    required init?(coder:NSCoder){fatalError()}
    @objc private func addExtensions() { edit() }
    func rebuild(visible:ExtensionPin? = nil) {
        cards.forEach { $0.removeFromSuperview() }
        cards = store.pins.enumerated().map { n,pin in
            let tile = PinTile(pin:pin,compact:true)
            tile.frame = NSRect(x:CGFloat(n)*44+2,y:4,width:40,height:40)
            tile.choose = { [weak self] p in self?.open?(p) }
            tile.context = { [weak self] p in self?.contextMenu(p) }
            strip.addSubview(tile)
            return tile
        }
        strip.setFrameSize(NSSize(width:CGFloat(cards.count)*44,height:48))
        scroll.isHidden = cards.isEmpty
        empty.isHidden = !cards.isEmpty
        plus.isHidden = cards.isEmpty
        needsLayout = true
        if let visible, let card = cards.first(where: {$0.pin.identity == visible.identity}) {
            layoutSubtreeIfNeeded()
            strip.scrollToVisible(card.frame)
        }
        changed()
    }
    func toggle(_ pin:ExtensionPin) {
        if store.contains(pin) { store.remove(pin); rebuild() }
        else { store.put(pin); rebuild(visible:pin) }
    }
    private func contextMenu(_ pin:ExtensionPin)->NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        m.addItem(CommandItem(L("Open"),symbol:"arrow.up.forward") { [weak self] in self?.open?(pin) })
        m.addItem(.separator())
        for step in [-1,1] {
            let item = CommandItem(L(step == -1 ? "Move left" : "Move right"),symbol:step == -1 ? "arrow.left":"arrow.right") { [weak self] in
                self?.store.shift(pin,by:step); self?.rebuild(visible:pin)
            }
            if let i = store.pins.firstIndex(of:pin) { item.isEnabled = store.pins.indices.contains(i+step) }
            m.addItem(item)
        }
        m.addItem(.separator())
        m.addItem(CommandItem(L("Remove shortcut"),symbol:"minus.circle") { [weak self] in
            self?.store.remove(pin); self?.rebuild()
        })
        return m
    }
    override func layout() {
        super.layout()
        let w = bounds.width
        let c = min(136,ceil(caption.intrinsicContentSize.width)+5)
        caption.frame = NSRect(x:17,y:22,width:c,height:18)
        plus.frame = NSRect(x:w-46,y:16,width:30,height:30)
        scroll.frame = NSRect(x:26+c,y:7,width:max(1,w-c-80),height:48)
        let ew = min(ceil(empty.intrinsicContentSize.width)+10,max(1,w-c-58))
        empty.frame = NSRect(x:max(c+26,(w-ew)/2),y:15,width:ew,height:32)
        divider.frame = NSRect(x:0,y:0,width:w,height:1)
    }
    override func draw(_ dirtyRect:NSRect) {
        if !cursor.isHidden {
            NSColor.controlAccentColor.withAlphaComponent(0.08).setFill()
            NSBezierPath(roundedRect:bounds.insetBy(dx:6,dy:4),xRadius:14,yRadius:14).fill()
        }
    }
    private func drag(_ sender:NSDraggingInfo)->NSDragOperation {
        guard let source = sender.draggingSource as? PinTile, source.window === window,
              sender.draggingPasteboard.string(forType:pinType) == source.pin.identity else { return [] }
        let local = convert(sender.draggingLocation,from:nil)
        if !cards.isEmpty {
            var p = scroll.contentView.bounds.origin
            let maxX = max(0,strip.frame.width-scroll.contentSize.width)
            if local.x < scroll.frame.minX+12 { p.x = max(0,p.x-7) }
            if local.x > scroll.frame.maxX-12 { p.x = min(maxX,p.x+7) }
            scroll.contentView.scroll(to:p); scroll.reflectScrolledClipView(scroll.contentView)
        }
        let slot = BandLayout.insertion(x:strip.convert(local,from:self).x,count:cards.count)
        destination = slot
        let x = convert(CGPoint(x:CGFloat(slot)*44,y:0),from:strip).x
        cursor.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        cursor.frame = NSRect(x:min(scroll.frame.maxX,max(scroll.frame.minX,x))-1,y:15,width:3,height:32)
        cursor.isHidden = false; needsDisplay = true
        return source.compact ? .move:.copy
    }
    private func reset() { cursor.isHidden = true; destination = nil; needsDisplay = true }
    override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation { drag(sender) }
    override func draggingUpdated(_ sender:NSDraggingInfo)->NSDragOperation { drag(sender) }
    override func draggingExited(_ sender:NSDraggingInfo?) { reset() }
    override func draggingEnded(_ sender:NSDraggingInfo) { reset() }
    override func performDragOperation(_ sender:NSDraggingInfo)->Bool {
        defer { reset() }
        guard let source = sender.draggingSource as? PinTile, source.window === window,
              let slot = destination, sender.draggingPasteboard.string(forType:pinType) == source.pin.identity else { return false }
        let pin = source.pin
        store.put(pin,before:slot)
        DispatchQueue.main.async { [weak self] in self?.rebuild(visible:pin) }
        return true
    }
}

final class ExtensionPicker: NSView {
    private let modes = NSSegmentedControl()
    private let done = NSButton()
    private let refresh = ActionButton("arrow.clockwise",help:L("Refresh"),points:13)
    private let help = label("",11,.regular,.secondaryLabelColor)
    private let message = label("",13,.regular,.secondaryLabelColor)
    private let enable = NSButton()
    private let scroll = NSScrollView()
    private let rows = PinStripCanvas()
    private var cards:[PinTile] = []
    private weak var band:ExtensionBand?
    private var generation = 0
    var close:()->Void = {}
    var authorize:()->Void = {}
    override init(frame:NSRect) {
        super.init(frame:frame)
        modes.segmentCount = MenuExtras.supported ? 2 : 1
        modes.setLabel(L("System Settings"),forSegment:0)
        if MenuExtras.supported { modes.setLabel(L("Menu bar"),forSegment:1) }
        modes.trackingMode = .selectOne
        modes.controlSize = .small; modes.segmentStyle = .automatic
        modes.target = self; modes.action = #selector(reload)
        modes.setAccessibilityLabel(L("Extensions"))
        done.title = L("Done"); done.bezelStyle = .rounded; done.target = self; done.action = #selector(finish)
        enable.title = L("Allow access…"); enable.bezelStyle = .rounded; enable.target = self; enable.action = #selector(grant)
        refresh.handler = { [weak self] in self?.reload() }
        message.alignment = .center; message.lineBreakMode = .byWordWrapping; message.maximumNumberOfLines = 3
        help.lineBreakMode = .byTruncatingTail
        scroll.drawsBackground = false; scroll.contentView.drawsBackground = false
        scroll.documentView = rows; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.hasHorizontalScroller = false; scroll.borderType = .noBorder
        scroll.automaticallyAdjustsContentInsets = false
        [modes,done,refresh,scroll,help,message,enable].forEach { addSubview($0) }
        isHidden = true
    }
    required init?(coder:NSCoder) { fatalError() }
    @objc private func finish() { close() }
    @objc private func grant() { authorize() }
    func present(_ band:ExtensionBand) {
        self.band = band
        isHidden = false
        modes.selectedSegment = MenuExtras.supported ? 1:0
        reload()
    }
    func dismiss() {
        generation += 1; isHidden = true
        cards.forEach { $0.removeFromSuperview() }; cards = []
    }
    func updateSelection() {
        for tile in cards { tile.selected = band?.store.contains(tile.pin) == true }
    }
    func refreshIfAuthorized() {
        if !isHidden && modes.selectedSegment == 1 && MenuExtras.authorized && !enable.isHidden { reload() }
    }
    @objc private func reload() {
        generation += 1
        let token = generation
        cards.forEach { $0.removeFromSuperview() }; cards = []
        message.isHidden = true; enable.isHidden = true; scroll.isHidden = true
        let fromBar = modes.selectedSegment == 1
        refresh.isHidden = !fromBar
        refresh.isEnabled = true
        help.stringValue = fromBar ? L("Click or drag up") : L("These shortcuts open System Settings.")
        help.toolTip = help.stringValue
        needsLayout = true
        if !fromBar { populate(ExtensionPin.system); return }
        message.isHidden = false
        if !MenuExtras.authorized {
            message.stringValue = L("Allow Accessibility to list and open menu bar items.")
            enable.isHidden = false
            return
        }
        refresh.isEnabled = false
        message.stringValue = L("Looking for menus…")
        MenuExtras.scan { [weak self] pins in
            guard let self, self.generation == token && !self.isHidden else { return }
            self.refresh.isEnabled = true
            if !MenuExtras.authorized { self.reload(); return }
            if pins.isEmpty { self.message.stringValue = L("No compatible menus found."); return }
            self.populate(pins)
        }
    }
    private func populate(_ pins:[ExtensionPin]) {
        message.isHidden = true; scroll.isHidden = false
        cards = pins.map { pin in
            let tile = PinTile(pin:pin,compact:false)
            tile.choose = { [weak self] p in self?.band?.toggle(p) }
            rows.addSubview(tile)
            return tile
        }
        updateSelection()
        scroll.contentView.scroll(to:.zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        needsLayout = true
    }
    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        guard w > 200 && h > 95 else { return }
        let dw = max(70,ceil(done.intrinsicContentSize.width)+8)
        done.frame = NSRect(x:w-dw-12,y:h-37,width:dw,height:30)
        refresh.frame = NSRect(x:w-dw-47,y:h-35,width:27,height:27)
        modes.frame = NSRect(x:15,y:h-36,width:min(w-dw-72,max(150,modes.intrinsicContentSize.width+12)),height:27)
        help.frame = NSRect(x:19,y:h-58,width:w-38,height:17)
        scroll.frame = NSRect(x:12,y:6,width:w-24,height:max(1,h-69))
        let usable = max(1,scroll.contentSize.width-6)
        let cols = min(4,max(1,Int(usable/210)))
        let cellW = floor(usable/CGFloat(cols))
        let height = CGFloat((cards.count+cols-1)/cols)*45
        rows.frame.size = NSSize(width:usable,height:max(scroll.contentSize.height,height))
        for (i,tile) in cards.enumerated() {
            tile.frame = NSRect(x:3+CGFloat(i%cols)*cellW,y:CGFloat(i/cols)*45,width:cellW-6,height:39)
        }
        let y = max(0,(h-67)/2)
        message.frame = NSRect(x:28,y:y-(enable.isHidden ? 21:3),width:w-56,height:45)
        let ew = max(128,ceil(enable.intrinsicContentSize.width)+12)
        enable.frame = NSRect(x:(w-ew)/2,y:max(2,y-42),width:ew,height:32)
    }
}
