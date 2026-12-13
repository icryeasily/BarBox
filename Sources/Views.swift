import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers
import Quartz

func symbol(_ name: String, _ points: CGFloat, _ weight: NSFont.Weight = .regular) -> NSImage? {
    NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: points, weight: weight))
}

func label(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight = .regular,
           _ color: NSColor = .labelColor) -> NSTextField {
    let v = NSTextField(labelWithString: text)
    v.font = .systemFont(ofSize: size, weight: weight)
    v.textColor = color
    v.lineBreakMode = .byTruncatingMiddle
    v.isSelectable = false
    return v
}

final class BoxPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    var onKey: ((NSEvent) -> Bool)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown && attachedSheet == nil && onKey?(event) == true { return }
        super.sendEvent(event)
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if attachedSheet == nil && onKey?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

final class ActionButton: NSButton {
    var handler: () -> Void = {}
    private var hovered = false
    private var tracking: NSTrackingArea?
    var marked = false { didSet { needsDisplay = true; contentTintColor = marked ? .controlAccentColor : .labelColor } }
    init(_ name: String, help: String, points: CGFloat = 15) {
        super.init(frame: .zero)
        isBordered = false
        title = ""
        imagePosition = .imageOnly
        image = symbol(name, points, .medium)
        imageScaling = .scaleNone
        contentTintColor = .labelColor
        toolTip = help
        setAccessibilityLabel(help)
        target = self
        action = #selector(invoke)
        focusRingType = .none
        setButtonType(.momentaryChange)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func invoke() { handler() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero, options: [.inVisibleRect,.activeAlways,.mouseEnteredAndExited],owner:self,userInfo:nil)
        addTrackingArea(t)
        tracking = t
    }
    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        if (hovered || isHighlighted || marked) && isEnabled {
            let color: NSColor = marked ? .controlAccentColor : .labelColor
            color.withAlphaComponent(isHighlighted ? 0.18 : (marked ? 0.13 : 0.08)).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1,dy: 1),xRadius:9,yRadius:9).fill()
        }
        super.draw(dirtyRect)
    }
}

final class Lights: NSView {
    private var tracking: NSTrackingArea?
    let close = NSButton(), collapse = NSButton(), zoom = NSButton()
    private var group: [NSButton] { [close,collapse,zoom] }
    private var hover = false { didSet { needsDisplay = true } }
    override init(frame: NSRect) {
        super.init(frame: frame)
        for (i,b) in group.enumerated() {
            b.isBordered = false
            b.title = ""
            b.focusRingType = .none
            b.frame = NSRect(x: i * 20, y: 1, width: 18,height: 20)
            b.setButtonType(.momentaryChange)
            b.toolTip = [L("Close"), L("Hide"), L("Maximize or restore")][i]
            b.setAccessibilityLabel(b.toolTip)
            addSubview(b)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect:.zero, options:[.inVisibleRect,.activeAlways,.mouseEnteredAndExited],owner:self,userInfo:nil)
        addTrackingArea(t)
        tracking = t
    }
    override func mouseEntered(with event: NSEvent) { hover = true }
    override func mouseExited(with event: NSEvent) { hover = false }
    override func draw(_ dirtyRect: NSRect) {
        let colors = [NSColor(srgbRed:1,green:0.37,blue:0.34,alpha:1),
                      NSColor(srgbRed:1,green:0.75,blue:0.18,alpha:1),
                      NSColor(srgbRed:0.15,green:0.79,blue:0.25,alpha:1)]
        for (i,b) in group.enumerated() {
            let c = NSPoint(x:b.frame.midX,y:b.frame.midY)
            let p = NSBezierPath(ovalIn: NSRect(x:c.x-6,y:c.y-6,width:12,height:12))
            colors[i].setFill(); p.fill()
            NSColor.black.withAlphaComponent(0.13).setStroke(); p.lineWidth = 0.5; p.stroke()
            if hover {
                NSColor.black.withAlphaComponent(0.6).setStroke()
                let g = NSBezierPath(); g.lineWidth = 1.15; g.lineCapStyle = .round
                if i == 0 {
                    g.move(to: .init(x:c.x-2.45,y:c.y-2.45)); g.line(to:.init(x:c.x+2.45,y:c.y+2.45))
                    g.move(to: .init(x:c.x-2.45,y:c.y+2.45)); g.line(to:.init(x:c.x+2.45,y:c.y-2.45))
                } else {
                    g.move(to:.init(x:c.x-3,y:c.y)); g.line(to:.init(x:c.x+3,y:c.y))
                    if i == 2 { g.move(to:.init(x:c.x,y:c.y-3)); g.line(to:.init(x:c.x,y:c.y+3)) }
                }
                g.stroke()
            }
        }
    }
}

/// A drop target on top of NSStatusBarButton handles drops without opening the panel.
class DropSurface: NSView {
    var accept: ((NSPasteboard) -> Bool)?
    var hover: ((Bool) -> Void)?
    var localSource: NSView?
    override init(frame: NSRect) {
        super.init(frame:frame)
        registerForDraggedTypes(Board.dragTypes)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if let own = localSource, (sender.draggingSource as? NSView) === own { return [] }
        guard Board.canRead(sender.draggingPasteboard) else { return [] }
        hover?(true)
        return .copy
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { hover?(false) }
    override func draggingEnded(_ sender: NSDraggingInfo) { hover?(false) }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        hover?(false)
        return accept?(sender.draggingPasteboard) ?? false
    }
}
final class StatusTarget: DropSurface {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var click: ((Bool) -> Void)?
    var pull: ((NSPoint, Bool) -> Void)?
    private var start: NSPoint?
    private var pulled = false
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { click?(true); return }
        start = NSEvent.mouseLocation
        pulled = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let mouse = NSEvent.mouseLocation
        if start.y - mouse.y > 4 { pulled = true }
        if pulled { pull?(mouse, false) }
    }
    override func mouseUp(with event: NSEvent) {
        guard start != nil else { return }
        start = nil
        if pulled { pull?(NSEvent.mouseLocation, true) }
        else if bounds.contains(convert(event.locationInWindow,from:nil)) { click?(false) }
        pulled = false
    }
    override func rightMouseDown(with event: NSEvent) { click?(true) }
}

final class PassThrough: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class GlassHost: DropSurface {
    private var backdrop: NSView?
    let content = NSView()
    private let tip = NSVisualEffectView()
    private let shape = CAShapeLayer()
    private let outline = CAShapeLayer()
    private let highlight = PassThrough()
    var arrow: CGFloat = 300 { didSet { needsLayout = true } }
    static let pad: CGFloat = 10
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        tip.blendingMode = .behindWindow
        tip.material = .popover
        tip.state = .active
        tip.wantsLayer = true
        tip.layer?.mask = shape
        addSubview(tip)
        highlight.wantsLayer = true
        highlight.layer?.addSublayer(outline)
        highlight.isHidden = true
        outline.lineWidth = 2
        outline.lineDashPattern = [7,4]
        outline.lineCap = .round
        hover = { [weak self] value in
            self?.highlight.isHidden = !value
            self?.outline.strokeColor = NSColor.controlAccentColor.cgColor
            self?.outline.fillColor = NSColor.controlAccentColor.withAlphaComponent(0.10).cgColor
        }
        replaceMaterial(solid:false)
    }
    required init?(coder: NSCoder) { fatalError() }
    func replaceMaterial(solid: Bool) {
        content.removeFromSuperview()
        backdrop?.removeFromSuperview()
        let b: NSView
        if solid {
            let view = NSView()
            view.wantsLayer = true
            view.layer?.cornerRadius = 21
            view.layer?.cornerCurve = .continuous
            view.layer?.masksToBounds = true
            view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            view.addSubview(content)
            b = view
        } else if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.cornerRadius = 21
            glass.contentView = content
            b = glass
        } else {
            let effect = NSVisualEffectView()
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.material = .popover
            effect.wantsLayer = true
            effect.layer?.cornerRadius = 20
            effect.layer?.masksToBounds = true
            effect.addSubview(content)
            b = effect
        }
        backdrop = b
        addSubview(b)
        addSubview(highlight, positioned: .above, relativeTo: b)
        content.autoresizingMask = [.width,.height]
        tip.material = solid ? .windowBackground : .popover
        needsLayout = true
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if let back = backdrop, type(of: back) == NSView.self {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                back.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            }
        }
    }
    override func layout() {
        super.layout()
        let box = NSRect(x:0,y:0,width:bounds.width,height:max(0,bounds.height-Self.pad))
        backdrop?.frame = box
        content.frame = box
        tip.frame = NSRect(x: min(max(23,arrow-14),box.width-51),y:box.height-2,width:28,height:12)
        let path = CGMutablePath()
        path.move(to:.zero)
        path.addCurve(to: CGPoint(x:12,y:10),control1:CGPoint(x:6,y:1),control2:CGPoint(x:9,y:8))
        path.addQuadCurve(to:CGPoint(x:16,y:10),control:CGPoint(x:14,y:12))
        path.addCurve(to:CGPoint(x:28,y:0),control1:CGPoint(x:19,y:8),control2:CGPoint(x:22,y:1))
        path.closeSubpath()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        shape.frame = tip.bounds; shape.path = path
        highlight.frame = box
        outline.frame = box
        outline.path = CGPath(roundedRect:box.insetBy(dx:6,dy:6),cornerWidth:16,cornerHeight:16,transform:nil)
        CATransaction.commit()
    }
}

final class EmptyView: NSView {
    let icon = NSImageView()
    let title = label(L("Box is empty"), 16, .semibold)
    let subtitle = label(L("Drop files here or press ⌘V to paste."), 13, .regular, .secondaryLabelColor)
    var add: () -> Void = {}
    override init(frame:NSRect) {
        super.init(frame:frame)
        icon.image = symbol("folder.badge.plus", 48, .medium)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.contentTintColor = .tertiaryLabelColor
        title.alignment = .center
        subtitle.alignment = .center
        subtitle.lineBreakMode = .byWordWrapping
        subtitle.maximumNumberOfLines = 2
        [icon,title,subtitle].forEach { addSubview($0) }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        let c = bounds.midY.rounded()
        icon.frame = NSRect(x:bounds.midX-39,y:c+5,width:78,height:55)
        title.frame = NSRect(x:12,y:c-27,width:bounds.width-24,height:22)
        let h = subtitle.sizeThatFits(.init(width:bounds.width-48,height:50)).height.rounded(.up) + 2
        subtitle.frame = NSRect(x:24,y:c-36-h,width:bounds.width-48,height:h)
    }
    override func hitTest(_ p:NSPoint) -> NSView? { isHidden ? nil : (frame.contains(p) ? self : nil) }
    override func mouseDown(with event: NSEvent) { if event.clickCount == 2 { add() } }
}

final class TrayCollection: NSCollectionView {
    var onOpen: () -> Void = {}
    var menuForSelection: () -> NSMenu? = { nil }
    var onSelect: () -> Void = {}
    override func menu(for event: NSEvent) -> NSMenu? {
        let p = convert(event.locationInWindow, from:nil)
        if let idx = indexPathForItem(at:p) {
            if !selectionIndexPaths.contains(idx) { selectionIndexPaths = [idx] }
        } else { deselectAll(nil) }
        onSelect()
        return menuForSelection()
    }
    override func mouseDown(with event:NSEvent) {
        if event.clickCount == 2 && !event.modifierFlags.contains(.control),
           let index = indexPathForItem(at:convert(event.locationInWindow,from:nil)) {
            selectionIndexPaths = [index]
            onSelect()
            onOpen()
        } else { super.mouseDown(with:event) }
    }
}

final class CardView: NSView {
    let icon = NSImageView()
    let name = label("",13,.medium)
    let added = label("",11,.regular,.secondaryLabelColor)
    var grid = true { didSet { needsLayout = true } }
    var chosen = false { didSet { needsDisplay = true } }
    override init(frame:NSRect) {
        super.init(frame:frame)
        icon.imageScaling = .scaleProportionallyUpOrDown
        name.maximumNumberOfLines = 1
        name.lineBreakMode = .byTruncatingMiddle
        [icon,name,added].forEach { addSubview($0) }
        setAccessibilityElement(true)
        setAccessibilityRole(.cell)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect:NSRect) {
        if chosen {
            NSColor.controlAccentColor.withAlphaComponent(0.18).setFill()
            let path = NSBezierPath(roundedRect:bounds.insetBy(dx:1,dy:1),xRadius:grid ? 13:9,yRadius:grid ? 13:9)
            path.fill()
            NSColor.controlAccentColor.withAlphaComponent(0.50).setStroke(); path.lineWidth = 0.8; path.stroke()
        } else if !grid {
            NSColor.separatorColor.withAlphaComponent(0.24).setFill()
            NSRect(x:55,y:0,width:max(0,bounds.width-66),height:0.5).fill()
        }
    }
    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        if grid {
            icon.frame = NSRect(x:(w-62)/2,y:h-70,width:62,height:59)
            name.alignment = .center; added.alignment = .center
            name.frame = NSRect(x:6,y:25,width:w-12,height:18)
            added.frame = NSRect(x:4,y:8,width:w-8,height:15)
        } else {
            icon.frame = NSRect(x:10,y:(h-32)/2,width:32,height:32)
            name.alignment = .left; added.alignment = .right
            let time = min(170, max(98, added.intrinsicContentSize.width+8))
            name.frame = NSRect(x:54,y:(h-18)/2,width:max(0,w-76-time),height:18)
            added.frame = NSRect(x:w-12-time,y:(h-16)/2,width:time,height:16)
        }
    }
}

final class BoxCell: NSCollectionViewItem {
    static let id = NSUserInterfaceItemIdentifier("barbox.file")
    private static let time: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .short; f.timeStyle = .short; f.doesRelativeDateFormatting = true
        return f
    }()
    private static let hours: DateFormatter = {
        let f = DateFormatter(); f.timeStyle = .short; return f
    }()
    private var request: QLThumbnailGenerator.Request?
    private var card: CardView { view as! CardView }
    override func loadView() { view = CardView(frame:.init(x:0,y:0,width:120,height:120)) }
    override var isSelected: Bool { didSet { if isViewLoaded { card.chosen = isSelected } } }
    override func prepareForReuse() {
        super.prepareForReuse()
        if let request { QLThumbnailGenerator.shared.cancel(request) }
        request = nil
        card.icon.image = nil
    }
    func configure(_ item:Item,grid:Bool,extensions:Bool) {
        let c = card
        c.grid = grid; c.chosen = isSelected
        c.name.stringValue = item.label(extensions:extensions)
        let date = Self.time.string(from:item.added)
        c.added.stringValue = grid && Calendar.current.isDateInToday(item.added)
            ? Self.hours.string(from:item.added) : date
        c.toolTip = "\(item.name)\n\(date)"
        c.setAccessibilityLabel("\(item.name), \(date)")
        c.icon.image = NSWorkspace.shared.icon(forFile:(item.application ?? item.url).path)
        if let request { QLThumbnailGenerator.shared.cancel(request) }
        request = nil
        guard !item.folder, !item.link, let type = UTType(filenameExtension:item.url.pathExtension),
              type.conforms(to:.image) || type.conforms(to:.pdf) || type.conforms(to:.movie) else { return }
        let sz:CGFloat = grid ? 64 : 32
        let r = QLThumbnailGenerator.Request(fileAt:item.url, size:.init(width:sz,height:sz),
                 scale:NSScreen.main?.backingScaleFactor ?? 2, representationTypes:.thumbnail)
        request = r
        QLThumbnailGenerator.shared.generateBestRepresentation(for:r) { [weak self] rep, _ in
            DispatchQueue.main.async {
                guard let self, self.request === r, let rep else { return }
                self.card.icon.image = rep.nsImage
            }
        }
    }
}
