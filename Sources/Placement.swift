import Foundation

/// All placement is measured in screen points. A status item can temporarily report
/// its origin at the bottom of the display before SystemUIServer positions it.
struct Placement {
    let frame: CGRect
    let arrow: CGFloat
    init(screen: CGRect, available area: CGRect, bar: CGRect, preferred: CGSize,
         maximized: Bool, thickness: CGFloat) {
        let usable = bar.width > 0 && bar.height > 0 && bar.minY >= screen.maxY-max(64,thickness*2)
            && bar.minY <= screen.maxY && bar.midX >= screen.minX && bar.midX <= screen.maxX
        let anchor = usable ? bar.midX : area.maxX - min(260,area.width/2)
        let top = min(area.maxY, usable ? bar.minY : screen.maxY - thickness)
        let width = min(maximized ? area.width : preferred.width,area.width-16)
        let height = min(maximized ? area.height : preferred.height,top-area.minY-10)
        let left = min(max(area.minX+8,(anchor-width/2).rounded()),area.maxX-width-8)
        frame = CGRect(x:left,y:top-height-1,width:width,height:height)
        arrow = anchor - left
    }
}

struct PullTarget {
    // Releasing on the toolbar, strip, footer or outside the panel is cancellation.
    static func canDrop(point: CGPoint, content: CGRect) -> Bool {
        content.contains(point)
    }
}
