import AppKit

/// Ordinary AppKit drag sources. System status items are never rearranged or removed.
final class AppTile: NSView, NSDraggingSource {
    let url: URL
    let icon: NSImage
    let name: String
    var choose: ((URL) -> Void)?
    var underPointer = false { didSet { needsDisplay = true } }
    private var start: NSPoint?
    private var consumed = false
    private var tracking: NSTrackingArea?
    init(_ url: URL, name: String) {
        self.url = url
        self.name = name
        self.icon = NSWorkspace.shared.icon(forFile:url.path)
        super.init(frame:NSRect(x:0,y:0,width:46,height:46))
        toolTip = name + " · " + L("Drag to add, click to open")
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(name)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func accessibilityPerformPress() -> Bool { choose?(url); return true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect:.zero,options:[.inVisibleRect,.activeAlways,.mouseEnteredAndExited],owner:self,userInfo:nil)
        addTrackingArea(t); tracking = t
    }
    override func mouseEntered(with event:NSEvent) { underPointer = true }
    override func mouseExited(with event:NSEvent) { underPointer = false }
    override func draw(_ dirtyRect:NSRect) {
        if underPointer {
            NSColor.controlAccentColor.withAlphaComponent(0.23).setFill()
            NSBezierPath(roundedRect:bounds.insetBy(dx:1,dy:1),xRadius:12,yRadius:12).fill()
        }
        let inset: CGFloat = underPointer ? 2 : 4
        icon.draw(in:bounds.insetBy(dx:inset,dy:inset))
    }
    override func mouseDown(with event:NSEvent) { start = event.locationInWindow; consumed = false }
    override func mouseUp(with event:NSEvent) {
        guard start != nil && !consumed else { return }
        start = nil
        if bounds.contains(convert(event.locationInWindow,from:nil)) { choose?(url) }
    }
    override func mouseDragged(with event:NSEvent) {
        guard let start, !consumed,
              hypot(event.locationInWindow.x-start.x,event.locationInWindow.y-start.y) >= 3 else { return }
        consumed = true
        let drag = NSDraggingItem(pasteboardWriter: url as NSURL)
        drag.setDraggingFrame(bounds.insetBy(dx:3,dy:3),contents:icon)
        beginDraggingSession(with:[drag],event:event,source:self)
    }
    func draggingSession(_ session:NSDraggingSession,sourceOperationMaskFor context:NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .copy : []
    }
    func draggingSession(_ session:NSDraggingSession,endedAt screenPoint:NSPoint,operation:NSDragOperation) {
        start = nil
        underPointer = false
    }
    override func menu(for event:NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(CommandItem(L("Add"),symbol:"plus.circle") { [weak self] in
            guard let self else { return }; self.add?(self.url)
        })
        menu.addItem(CommandItem(L("Open"),symbol:"arrow.up.forward.app") { [weak self] in
            guard let self else { return }; self.choose?(self.url)
        })
        return menu
    }
    var add: ((URL)->Void)?
}

final class AppShelf: NSView {
    let caption = label(L("Open apps"),11,.medium,.secondaryLabelColor)
    private let scroller = NSScrollView()
    private let strip = NSView()
    private let pick = NSButton()
    private let line = NSBox()
    private var tiles: [AppTile] = []
    private var hovering: AppTile?
    var onOpen: ((URL)->Void)?
    var onAdd: ((URL)->Void)?
    var browse: ()->Void = {}
    override init(frame:NSRect) {
        super.init(frame:frame)
        scroller.drawsBackground = false
        scroller.borderType = .noBorder
        scroller.hasHorizontalScroller = true
        scroller.scrollerStyle = .overlay
        scroller.hasVerticalScroller = false
        scroller.autohidesScrollers = true
        scroller.documentView = strip
        scroller.automaticallyAdjustsContentInsets = false
        scroller.contentView.drawsBackground = false
        pick.title = L("Choose…")
        pick.bezelStyle = .rounded
        pick.controlSize = .regular
        pick.target = self
        pick.action = #selector(browseFiles)
        pick.toolTip = L("Apps, files and folders") + "  ⌘O"
        line.boxType = .separator
        caption.toolTip = L("Drag to add, click to open")
        [scroller,caption,pick,line].forEach { addSubview($0) }
        setAccessibilityLabel(L("Open apps"))
    }
    required init?(coder:NSCoder) { fatalError() }
    @objc private func browseFiles() { browse() }
    func reload() {
        tiles.forEach { $0.removeFromSuperview() }
        tiles.removeAll()
        hovering = nil
        caption.stringValue = L("Open apps")
        var seen = Set<String>()
        let candidates = NSWorkspace.shared.runningApplications.compactMap { app -> (URL,String,Bool)? in
            guard app.activationPolicy != .prohibited, !app.isTerminated,
                  let url = app.bundleURL, url.pathExtension.lowercased() == "app",
                  app.bundleIdentifier != Bundle.main.bundleIdentifier,
                  !url.path.contains(".app/Contents/"),
                  !url.path.contains("/System/Library/CoreServices/") || app.bundleIdentifier == "com.apple.finder",
                  !url.path.contains("/System/Library/PrivateFrameworks/"),
                  seen.insert(url.path).inserted else { return nil }
            let name = app.localizedName ?? url.deletingPathExtension().lastPathComponent
            return (url,name,app.activationPolicy == .accessory)
        }.sorted { a,b in
            if a.2 != b.2 { return a.2 }
            return a.1.localizedStandardCompare(b.1) == .orderedAscending
        }
        for (u,n,_) in candidates {
            let item = AppTile(u,name:n)
            item.frame.origin = NSPoint(x:CGFloat(tiles.count)*48,y:3)
            item.choose = { [weak self] url in self?.onOpen?(url) }
            item.add = { [weak self] url in self?.onAdd?(url) }
            strip.addSubview(item)
            tiles.append(item)
        }
        strip.frame.size = NSSize(width:CGFloat(tiles.count)*48,height:52)
        scroller.contentView.scroll(to:.zero)
        scroller.reflectScrolledClipView(scroller.contentView)
        needsLayout = true
    }
    func trackPull(at point:NSPoint, finished:Bool) -> URL? {
        if point.y >= 0 {
            hovering?.underPointer = false
            let inside = scroller.frame.contains(point)
            hovering = inside ? tiles.first { $0.bounds.contains($0.convert(point,from:self)) } : nil
            hovering?.underPointer = true
            caption.stringValue = hovering?.name ?? L("Open apps")
        }
        guard finished else { return nil }
        let app = point.y < 0 && point.x >= 0 && point.x <= bounds.width ? hovering?.url : nil
        hovering?.underPointer = false; hovering = nil
        caption.stringValue = L("Open apps")
        return app
    }
    override func layout() {
        super.layout()
        let w = bounds.width
        let bw = min(max(pick.intrinsicContentSize.width+8,78),126)
        let cw:CGFloat = w < 550 ? 81 : 108
        caption.frame = NSRect(x:17,y:22,width:cw-10,height:16)
        pick.frame = NSRect(x:w-bw-12,y:14,width:bw,height:32)
        scroller.frame = NSRect(x:cw+12,y:4,width:max(1,w-cw-bw-32),height:52)
        line.frame = NSRect(x:0,y:0,width:w,height:1)
    }
}
