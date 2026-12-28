import AppKit

final class RegionPanel:NSPanel {
    override var canBecomeKey:Bool { true }
}

final class RegionPicker:NSView {
    var complete: ((NSRect?) -> Void)?
    private var anchor:CGPoint?
    private var draft:NSRect?
    private var message = "拖出书写区域    ·    按住 Shift 保持触控板比例    ·    Esc 取消"
    override var acceptsFirstResponder:Bool { true }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.crosshair) }
    private func location(_ event:NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow,from:nil)
        return CGPoint(x:max(0,min(bounds.width,p.x)), y:max(0,min(bounds.height,p.y)))
    }
    override func mouseDown(with event:NSEvent) {
        anchor = location(event)
        draft = nil
        needsDisplay = true
    }
    override func mouseDragged(with event:NSEvent) {
        guard let anchor else { return }
        draft = Self.rectangle(from:anchor,to:location(event),locked:event.modifierFlags.contains(.shift))
        needsDisplay = true
    }
    override func mouseUp(with event:NSEvent) {
        mouseDragged(with:event)
        anchor = nil
        guard let draft, draft.width >= 36, draft.height >= 36 else {
            self.draft = nil
            message = "选区太小，请重新拖动    ·    Esc 取消"
            needsDisplay = true
            return
        }
        complete?(draft)
    }
    override func rightMouseDown(with event:NSEvent) { complete?(nil) }
    override func cancelOperation(_ sender:Any?) { complete?(nil) }
    static func rectangle(from start:CGPoint,to end:CGPoint,locked:Bool) -> NSRect {
        var w = abs(end.x-start.x), h = abs(end.y-start.y)
        if locked {
            // Sensor surface width/height reported by the built-in trackpad.
            let ratio = 12194.0 / 7408.0
            w = min(w,h*ratio)
            h = w/ratio
        }
        return NSRect(x:end.x < start.x ? start.x-w : start.x,
                      y:end.y < start.y ? start.y-h : start.y,width:w,height:h)
    }
    override func draw(_ dirtyRect:NSRect) {
        NSColor.black.withAlphaComponent(0.24).setFill()
        dirtyRect.fill(using:.copy)
        if let draft {
            NSColor.black.withAlphaComponent(0.015).setFill()
            draft.fill(using:.copy)
            Ink.drawGuide(draft,selecting:true)
        }
        let text = draft.map { "\(Int($0.width)) × \(Int($0.height))   松开开始书写" } ?? message
        let title = NSAttributedString(string:text,attributes:[
            .font:NSFont.systemFont(ofSize:14,weight:.medium),.foregroundColor:NSColor.white
        ])
        let size = title.size()
        var box = NSMakeRect(bounds.midX-size.width/2-14,bounds.maxY-78,size.width+28,size.height+18)
        if let draft {
            let y = draft.maxY+10+box.height < bounds.maxY ? draft.maxY+10 : max(6,draft.minY-box.height-10)
            box.origin = CGPoint(x:max(6,min(bounds.maxX-box.width-6,draft.midX-box.width/2)),y:y)
        }
        if box.width <= bounds.width {
            NSColor(white:0.1,alpha:0.92).setFill()
            NSBezierPath(roundedRect:box,xRadius:10,yRadius:10).fill()
            title.draw(at:CGPoint(x:box.minX+14,y:box.minY+9))
        }
    }
}

extension Ink {
    static func drawGuide(_ rect:NSRect,selecting:Bool) {
        let edge = NSBezierPath(rect:rect)
        NSColor.white.withAlphaComponent(selecting ? 0.9 : 0.55).setStroke()
        edge.lineWidth = 2.5
        edge.stroke()
        NSColor(srgbRed:0.06,green:0.47,blue:0.99,alpha:selecting ? 1 : 0.77).setStroke()
        if !selecting { edge.setLineDash([5,5],count:2,phase:0) }
        edge.lineWidth = 1.2
        edge.stroke()
        let corners = NSBezierPath()
        for x in [rect.minX,rect.maxX] {
            for y in [rect.minY,rect.maxY] {
                corners.move(to:CGPoint(x:x+(x==rect.minX ? 10 : -10),y:y))
                corners.line(to:CGPoint(x:x,y:y))
                corners.line(to:CGPoint(x:x,y:y+(y==rect.minY ? 10 : -10)))
            }
        }
        corners.lineWidth = 2.6
        corners.lineCapStyle = .round
        corners.stroke()
    }
}
