import AppKit

struct Placement {
    var xLocked = false
    var yLocked = false
    static let barCenter: CGFloat = 33
    // Align the top edge with Spotlight on the reference display.
    static let verticalOffset: CGFloat = 60

    static func home(in frame: NSRect, width: CGFloat) -> NSPoint {
        NSPoint(x: round(frame.midX - width/2), y: round(frame.maxY - frame.height/3 + barCenter - verticalOffset))
    }

    static func restoredY(_ coords: [Double], in frame: NSRect) -> CGFloat {
        // Older builds saved only the normalized center, including snapped positions.
        let snapped = coords.count == 3 ? coords[2] == 1 : abs(coords[1] - 2.0/3) * frame.height <= 0.51
        if snapped { return home(in:frame,width:0).y }
        return round(frame.minY + frame.height*coords[1] + barCenter)
    }

    static func clamp(_ point: NSPoint, to screen: NSRect, size: NSSize) -> NSPoint {
        NSPoint(x: max(screen.minX,min(point.x,screen.maxX-size.width)),
                y: min(screen.maxY,max(point.y,screen.minY+size.height)))
    }

    mutating func snap(_ raw: NSPoint, in frame: NSRect, width: CGFloat) -> NSPoint {
        let home = Self.home(in:frame,width:width)
        xLocked = abs(raw.x-home.x) <= (xLocked ? 21 : 10)
        yLocked = abs(raw.y-home.y) <= (yLocked ? 21 : 10)
        return NSPoint(x:xLocked ? home.x : raw.x, y:yLocked ? home.y : raw.y)
    }
}

final class DragGrip: NSImageView {
    override func resetCursorRects() { addCursorRect(bounds,cursor:.openHand) }
}

// Thin, mouse-transparent guides stay behind the panel during alignment.
private final class Guide: NSWindow {
    init() {
        super.init(contentRect:.zero,styleMask:.borderless,backing:.buffered,defer:true)
        ignoresMouseEvents = true
        isOpaque = false
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient]
        backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.65)
    }
    func display(_ rect: NSRect, locked: Bool, below panel: NSPanel) {
        guard locked else { if isVisible { orderOut(nil) }; return }
        if frame != rect { setFrame(rect,display:true) }
        if !isVisible { order(.below,relativeTo:panel.windowNumber) }
    }
}

extension Launcher {
    static func positionKey(_ screen: NSScreen) -> String {
        let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return "position." + (id?.stringValue ?? screen.localizedName)
    }

    func restore(_ screen: NSScreen) {
        let f = screen.visibleFrame
        anchor = Placement.home(in:f,width:width)
        if let coords = UserDefaults.standard.array(forKey:Self.positionKey(screen)) as? [Double], (2...3).contains(coords.count) {
            anchor = NSPoint(x:round(f.minX + f.width*coords[0] - width/2),
                             y:Placement.restoredY(coords,in:f))
        }
        displayBounds = f
    }

    func drag(_ down: NSEvent) {
        let origin = panel.convertPoint(toScreen:down.locationInWindow)
        let start = NSPoint(x:panel.frame.minX,y:panel.frame.maxY)
        var snap = Placement()
        var destination: NSScreen?
        let vertical = Guide(), horizontal = Guide()
        defer { vertical.orderOut(nil); horizontal.orderOut(nil) }
        NSCursor.closedHand.push()
        defer { NSCursor.pop() }
        while let event = panel.nextEvent(matching:[.leftMouseDragged,.leftMouseUp]) {
            if event.type == .leftMouseUp { break }
            let mouse = NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where:{ $0.frame.contains(mouse) }) else { continue }
            let raw = NSPoint(x:start.x+mouse.x-origin.x,y:start.y+mouse.y-origin.y)
            let previous = snap
            displayBounds = screen.visibleFrame
            let target = snap.snap(raw,in:displayBounds,width:width)
            if (snap.xLocked && !previous.xLocked) || (snap.yLocked && !previous.yLocked) {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment,performanceTime:.now)
            }
            anchor = Placement.clamp(target,to:displayBounds,size:panel.frame.size)
            panel.setFrameTopLeftPoint(anchor)
            let f = displayBounds
            let home = Placement.home(in:f,width:width)
            vertical.display(NSRect(x:home.x+width/2,y:f.minY,width:1,height:f.height),
                             locked:snap.xLocked && anchor.x == home.x,below:panel)
            horizontal.display(NSRect(x:f.minX,y:home.y-Placement.barCenter,width:f.width,height:1),
                               locked:snap.yLocked && anchor.y == home.y,below:panel)
            destination = screen
        }
        if let screen = destination {
            let f = displayBounds
            let coords = [Double((anchor.x+width/2-f.minX)/f.width),
                          Double((anchor.y-Placement.barCenter-f.minY)/f.height), snap.yLocked ? 1.0 : 0.0]
            UserDefaults.standard.set(coords,forKey:Self.positionKey(screen))
        }
    }
}
