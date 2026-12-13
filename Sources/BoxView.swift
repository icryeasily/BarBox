import AppKit
import Quartz

final class BoxView: NSView {
    let lights = Lights(frame:.zero)
    let shelf = AppShelf(frame:.zero)
    let band = ExtensionBand(frame:.zero)
    let extensionPicker = ExtensionPicker(frame:.zero)
    let back = ActionButton("chevron.left", help:L("Back")+"  ⌘[", points:13)
    let forward = ActionButton("chevron.right", help:L("Forward")+"  ⌘]", points:13)
    let heading = label(L("Box"),14,.semibold)
    let modes = NSSegmentedControl()
    let share = ActionButton("square.and.arrow.up", help:L("Share"))
    let add = ActionButton("plus.circle",help:L("Apps, files and folders")+"  ⌘O",points:17)
    let prefs = ActionButton("gearshape",help:L("Settings")+"  ⌘,",points:13)
    let pin = ActionButton("pin",help:L("Keep the box open"),points:13)
    let root = NSButton()
    let trail = label("",12,.regular,.secondaryLabelColor)
    let counter = label("",12,.regular,.secondaryLabelColor)
    let progress = NSProgressIndicator()
    let previewClose = ActionButton("xmark.circle.fill",help:L("Close")+"  esc",points:16)
    let scroll = NSScrollView()
    let collection = TrayCollection()
    let empty = EmptyView(frame:.zero)
    private(set) var preview: QLPreviewView?
    private let line = NSBox(), foot = NSBox(), divider = NSBox()
    let flow = NSCollectionViewFlowLayout()
    var grid = true
    var folderTitle = L("Box")
    var didChangeMode: (Bool) -> Void = { _ in }
    private var lastWidth: CGFloat = 0

    override init(frame:NSRect) {
        super.init(frame:frame)
        lights.autoresizingMask = []
        [line,foot,divider].forEach { $0.boxType = .separator }
        modes.segmentCount = 2
        modes.trackingMode = .selectOne
        modes.segmentStyle = .automatic
        modes.controlSize = .regular
        modes.focusRingType = .none
        modes.setImage(symbol("list.bullet",13,.medium), forSegment:0)
        modes.setImage(symbol("square.grid.2x2",13,.medium), forSegment:1)
        modes.setToolTip(L("List")+"  ⌘2",forSegment:0)
        modes.setToolTip(L("Grid")+"  ⌘1",forSegment:1)
        modes.setAccessibilityLabel(L("View"))
        modes.setWidth(30,forSegment:0); modes.setWidth(30,forSegment:1)
        modes.selectedSegment = 1
        modes.target = self; modes.action = #selector(pickedViewMode)
        share.isEnabled = false
        back.isEnabled = false
        forward.isEnabled = false
        root.isBordered = false
        root.title = L("Box")
        root.font = .systemFont(ofSize:12,weight:.medium)
        root.toolTip = L("Box")
        root.contentTintColor = .secondaryLabelColor
        root.focusRingType = .none
        counter.alignment = .right
        progress.style = .spinning
        progress.controlSize = .small
        progress.isDisplayedWhenStopped = false
        progress.isIndeterminate = true
        flow.sectionInset = NSEdgeInsets(top:10,left:12,bottom:10,right:12)
        flow.minimumInteritemSpacing = 4
        flow.minimumLineSpacing = 4
        flow.scrollDirection = .vertical
        collection.collectionViewLayout = flow
        collection.isSelectable = true
        collection.allowsMultipleSelection = true
        collection.allowsEmptySelection = true
        collection.backgroundColors = [.clear]
        collection.register(BoxCell.self, forItemWithIdentifier:BoxCell.id)
        collection.setDraggingSourceOperationMask([.copy,.move], forLocal:false)
        collection.setDraggingSourceOperationMask(.copy, forLocal:true)
        collection.unregisterDraggedTypes()
        collection.autoresizingMask = [.width]
        collection.setAccessibilityLabel(L("Box"))
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.contentView.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.documentView = collection
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = .init()
        scroll.unregisterDraggedTypes()
        previewClose.isHidden = true
        shelf.isHidden = true
        [scroll,empty,shelf,band,extensionPicker,lights,back,forward,heading,modes,share,add,root,trail,counter,prefs,pin,
         progress,previewClose,line,foot,divider].forEach { addSubview($0) }
    }
    required init?(coder:NSCoder){fatalError()}
    @objc private func pickedViewMode() { didChangeMode(modes.selectedSegment == 1) }

    func display(grid:Bool) {
        self.grid = grid
        modes.selectedSegment = grid ? 1 : 0
        flow.minimumLineSpacing = grid ? 4 : 0
        lastWidth = 0
        updateMetrics()
    }
    var columns: Int {
        let w = max(1,scroll.contentSize.width-24)
        return grid ? max(1,Int((w+4)/118)) : 1
    }
    func updateMetrics() {
        let w = scroll.contentSize.width
        guard w > 100 && w != lastWidth else { return }
        lastWidth = w
        let n = CGFloat(columns)
        flow.itemSize = NSSize(width:floor((w-25-(n-1)*4)/n),height:grid ? 119 : 47)
        flow.invalidateLayout()
    }
    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        guard w > 300, h > 180 else { return }
        let top = h-25
        lights.frame = NSRect(x:14,y:top-11,width:58,height:22)
        divider.frame = NSRect(x:83,y:top-10,width:1,height:20)
        back.frame = NSRect(x:92,y:top-14,width:28,height:28)
        forward.frame = NSRect(x:122,y:top-14,width:28,height:28)
        heading.frame = NSRect(x:159,y:top-10,width:max(20,w-334),height:20)
        add.frame = NSRect(x:w-46,y:top-16,width:32,height:32)
        share.frame = NSRect(x:w-82,y:top-16,width:32,height:32)
        modes.frame = NSRect(x:w-158,y:top-15,width:70,height:30)
        previewClose.frame = NSRect(x:w-120,y:top-15,width:30,height:30)
        line.frame = NSRect(x:0,y:h-50,width:w,height:1)
        foot.frame = NSRect(x:0,y:41,width:w,height:1)
        let rw = ceil(root.intrinsicContentSize.width) + 2
        root.frame = NSRect(x:15,y:9,width:rw,height:23)
        trail.frame = NSRect(x:19+rw,y:12,width:max(0,w-rw-290),height:17)
        prefs.frame = NSRect(x:w-39,y:7,width:28,height:27)
        pin.frame = NSRect(x:w-69,y:7,width:28,height:27)
        let countW = min(178,ceil(counter.intrinsicContentSize.width)+4)
        counter.frame = NSRect(x:w-80-countW,y:12,width:countW,height:17)
        progress.frame = NSRect(x:w-103-countW,y:13,width:15,height:15)
        let metrics = BandLayout(size:bounds.size,showingApps:!shelf.isHidden)
        band.frame = metrics.band
        shelf.frame = metrics.appRow
        let body = metrics.files
        extensionPicker.frame = body
        scroll.frame = body; empty.frame = body; preview?.frame = body
        updateMetrics()
    }
    func showApps(_ show:Bool) {
        guard shelf.isHidden == show else { return }
        if show { shelf.reload() }
        shelf.isHidden = !show
        empty.subtitle.stringValue = show ? L("Drag an app down to keep a shortcut.") : L("Drop files here or press ⌘V to paste.")
        empty.needsLayout = true
        add.marked = show
        add.image = symbol(show ? "xmark.circle" : "plus.circle",17,.medium)
        add.toolTip = show ? L("Close") : L("Add")
        add.setAccessibilityLabel(add.toolTip)
        needsLayout = true
        layoutSubtreeIfNeeded()
    }
    func showPreview(_ item: Item) {
        if preview == nil {
            let v = QLPreviewView(frame:scroll.frame,style:.normal)!
            v.autostarts = false
            v.shouldCloseWithWindow = false
            addSubview(v)
            preview = v
        }
        heading.stringValue = item.name
        modes.isHidden = true
        previewClose.isHidden = false
        scroll.isHidden = true
        empty.isHidden = true
        preview?.previewItem = item.url as NSURL
    }
    func hidePreview() {
        guard let preview else { return }
        preview.close(); preview.removeFromSuperview()
        self.preview = nil
        modes.isHidden = false
        previewClose.isHidden = true
        heading.stringValue = folderTitle
        scroll.isHidden = false
    }
}
