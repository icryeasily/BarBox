#if MENU_ACCESS
import AppKit
import ApplicationServices

/// An expanding, temporary status item does the hiding. It is never registered
/// with an autosave name and disappears with this process, even after a crash.
@MainActor
final class StatusBoundary: NSObject {
    private let folder:NSStatusItem
    private var divider:NSStatusItem?
    private let narrow:CGFloat = 18
    private var lastKnown:[MenuLocation] = []
    private var visibleIDs = Set<Int>()
    private var expectedHidden = Set<Int>()
    private var activeBounds = CGRect.zero
    private(set) var folded = false
    var manual:()->Void = {}
    init(_ folder:NSStatusItem) { self.folder = folder; super.init() }
    var exists:Bool { divider != nil }

    func attach() {
        guard divider == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength:narrow)
        divider = item
        let line = NSImage(size:NSSize(width:8,height:16),flipped:false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect:NSRect(x:rect.midX-1,y:1,width:2,height:14),xRadius:1,yRadius:1).fill()
            return true
        }
        line.isTemplate = true
        item.button?.image = line
        item.button?.toolTip = L("⌘-drag the icon left of the divider. Click the divider.")
        item.button?.setAccessibilityLabel(L("Hide saved icons"))
        item.button?.target = self
        item.button?.action = #selector(confirm)
    }
    @objc private func confirm() { manual() }
    func reveal() {
        guard folded else { return }
        folded = false
        divider?.length = narrow
    }
    func fold() {
        guard let divider, !folded else { return }
        folded = true
        divider.length = max(10000,(NSScreen.screens.map { $0.frame.width }.max() ?? 0)*2)
    }
    func detach() {
        reveal()
        if let divider { NSStatusBar.system.removeStatusItem(divider) }
        divider = nil
        lastKnown.removeAll()
        visibleIDs.removeAll()
        expectedHidden.removeAll()
    }

    /// CoreGraphics returns geometry for status windows without taking any
    /// screenshot. On Tahoe Control Center often owns the windows, so the PID
    /// isn't used to infer which program a slot belongs to.
    private func frame(_ window:NSWindow, top:CGFloat) -> CGRect {
        let r = window.frame
        return CGRect(x:r.minX,y:top-r.maxY,width:r.width,height:r.height)
    }
    func layout(_ locations:[MenuLocation]) -> BarLayout? {
        guard !folded, let edgeWindow = divider?.button?.window,
              let barWindow = folder.button?.window,
              let screen = barWindow.screen, screen == edgeWindow.screen,
              let top = NSScreen.screens.first?.frame.maxY else { return nil }
        let bounds = CGRect(x:screen.frame.minX,y:top-screen.frame.maxY,width:screen.frame.width,height:screen.frame.height)
        let bar = frame(barWindow,top:top), edge = frame(edgeWindow,top:top)
        let safe = screen.auxiliaryTopRightArea?.minX ?? screen.frame.minX
        guard edge.width < 90, edge.height >= 10, edge.minX >= safe, edge.maxX < bar.maxX,
              abs(bounds.minY-edge.minY) <= 10, abs(edge.midY-bar.midY) <= 6 else { return nil }
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String:Any]] else { return nil }
        let level = Int(CGWindowLevelForKey(.statusWindow))
        var slots = [BarSlot]()
        var hasEdge = false
        var live = Set<Int>(), left = Set<Int>()
        for w in windows {
            guard w[kCGWindowLayer as String] as? Int == level,
                  let id = w[kCGWindowNumber as String] as? Int,
                  let dict = w[kCGWindowBounds as String] as? [String:Any],
                  let box = CGRect(dictionaryRepresentation:dict as CFDictionary),
                  box.width >= 5, box.width < bounds.width/2, box.height > 8,
                  abs(edge.midY-box.midY) <= 10, box.midX >= bounds.minX, box.midX < bounds.maxX else { continue }
            if abs(box.midX-edge.midX) < 5 { hasEdge = true; continue }
            live.insert(id)
            if box.midX < edge.midX { left.insert(id) }
            if abs(box.midX-bar.midX) < 5 { slots.append(.init(key:BarSlot.folder,frame:box)); continue }
            let matches = locations.filter {
                abs($0.frame.midX-box.midX) <= min(9,box.width*0.42) && abs($0.frame.midY-box.midY) <= 10
            }
            // An unmatched or ambiguous item blocks collapse if it is on the left.
            let name = matches.count == 1 ? matches[0].pin.identity : "window.\(id)"
            slots.append(.init(key:name,frame:box))
        }
        guard hasEdge, slots.contains(where:{$0.key == BarSlot.folder}) else { return nil }
        // An extra exposed by AX but missing from the window list is still
        // an obstacle. Never fold over a partly enumerated left section.
        for item in locations where item.frame.midX >= bounds.minX && item.frame.midX < edge.minX
            && abs(item.frame.midY-edge.midY) <= 10 {
            guard slots.contains(where: { $0.key == item.pin.identity }) else { return nil }
        }
        lastKnown = locations
        visibleIDs = live
        expectedHidden = left
        activeBounds = bounds
        return BarLayout(slots:slots,edge:edge,screen:bounds,safeMinX:safe)
    }

    /// If macOS kept the originals on screen, or the divider displaced
    /// something else, leave the bar open instead of reporting success.
    func verifyFold() -> Bool {
        guard folded, !expectedHidden.isEmpty, let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly,.excludeDesktopElements], kCGNullWindowID) as? [[String:Any]] else { return false }
        let visible = Set(windows.compactMap { w -> Int? in
            guard let id = w[kCGWindowNumber as String] as? Int, visibleIDs.contains(id),
                  let dict = w[kCGWindowBounds as String] as? [String:Any],
                  let box = CGRect(dictionaryRepresentation:dict as CFDictionary),
                  activeBounds.contains(CGPoint(x:box.midX,y:box.midY)) else { return nil }
            return id
        })
        return visibleIDs.subtracting(expectedHidden) == visible
    }

    /// A single horizontal Command-drag. No keyboard events, menu commands
    /// or movement off the menu bar. Never grab an unidentified icon.
    func move(_ key:String, layout:BarLayout, to x:CGFloat) async -> Bool {
        // Do not interfere with a physical drag. Allow a short interval for
        // the user to release the Command key after selecting Quit with ⌘Q.
        for _ in 0..<18 {
            if !NSEvent.modifierFlags.contains(.command) { break }
            await pauseForBar(45)
        }
        let previousWindows = visibleIDs
        guard MenuExtras.authorized, CGPreflightPostEventAccess(),
              layout.accepts(key,at:x), let item = layout.find(key),
              NSEvent.pressedMouseButtons == 0,
              NSEvent.modifierFlags.intersection([.option,.control,.shift,.command]).isEmpty,
              let fresh = self.layout(lastKnown), fresh.edge == layout.edge, fresh.slots == layout.slots, visibleIDs == previousWindows,
              let source = CGEventSource(stateID:.combinedSessionState) else { return false }
        let start = CGPoint(x:item.x,y:item.frame.midY)
        let end = CGPoint(x:x,y:start.y)
        let cursor = CGEvent(source:nil)?.location
        func event(_ type:CGEventType, _ at:CGPoint) -> CGEvent? {
            guard let e = CGEvent(mouseEventSource:source,mouseType:type,mouseCursorPosition:at,mouseButton:.left) else { return nil }
            e.flags = .maskCommand
            e.setIntegerValueField(.mouseEventClickState,value:1)
            return e
        }
        guard let down = event(.leftMouseDown,start),let up = event(.leftMouseUp,end) else { return false }
        down.post(tap:.cghidEventTap)
        await pauseForBar(55)
        let steps = min(20,max(6,Int(abs(x-start.x)/14)))
        for i in 1...steps {
            let at = CGPoint(x:start.x+(x-start.x)*CGFloat(i)/CGFloat(steps),y:start.y)
            event(.leftMouseDragged,at)?.post(tap:.cghidEventTap)
            await pauseForBar(12)
        }
        await pauseForBar(50)
        up.post(tap:.cghidEventTap)
        await pauseForBar(35)
        if let cursor,let current = CGEvent(source:nil)?.location, hypot(current.x-end.x,current.y-end.y) < 2 {
            CGWarpMouseCursorPosition(cursor)
        }
        await pauseForBar(240)
        return true
    }
}

private func pauseForBar(_ ms:UInt64) async {
    try? await Task.sleep(nanoseconds:ms*1_000_000)
}

#endif
