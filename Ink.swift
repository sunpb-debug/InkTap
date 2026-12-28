import AppKit

// Screen overlay design adapted from PencilPad's Ink.h. All positions are
// normalized; the preview and the display need no hard-coded pad dimensions.
final class Ink: NSView {
    struct Line {
        var path: NSBezierPath
        var color: NSColor
        var first: CGPoint
        var dot: Bool
        var clip: NSRect?
    }
    var lines = [Line]()
    var background: CGImage?
    var tint = NSColor(srgbRed: 0.08, green: 0.43, blue: 0.99, alpha: 1)
    var target: CGPoint? { didSet { needsDisplay = true } }
    var projection: Projection? { didSet { needsDisplay = true } }
    func expireProjection(at time:Double) {
        if let projection, time - projection.time >= 0.18 { self.projection = nil }
    }
    var region:NSRect? { didSet { newLine = true; needsDisplay = true } }
    var showBoundary = true { didSet { needsDisplay = true } }
    var preview = false
    var newLine = true
    var lastPoint: CGPoint?
    var lastTime = -1.0
    var area: NSRect { preview ? bounds.insetBy(dx: 14, dy: 14) : (region ?? bounds) }
    func add(_ reading: Reading, begin: Bool) {
        let p = map(CGPoint(x:reading.x,y:reading.y))
        if begin || newLine || lines.isEmpty {
            let path = NSBezierPath()
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.lineWidth = preview ? 2.6 : 3.6
            path.move(to: p)
            lines.append(Line(path: path, color: tint, first: p, dot: true,clip:region))
            newLine = false
        } else {
            lines[lines.count - 1].path.line(to: p)
            if let first = lines.last?.first, hypot(first.x - p.x,first.y - p.y) > 0.5 {
                lines[lines.count - 1].dot = false
            }
        }
        lastPoint = p
        lastTime = reading.time
        needsDisplay = true
    }
    func reset() {
        lines.removeAll()
        newLine = true
        lastPoint = nil
        needsDisplay = true
    }
    func undo() {
        _ = lines.popLast()
        newLine = true
        lastPoint = nil
        needsDisplay = true
    }
    func paint() {
        for line in lines {
            NSGraphicsContext.saveGraphicsState()
            if let clip = line.clip { NSBezierPath(rect:clip).addClip() }
            line.color.set()
            if line.dot {
                NSBezierPath(ovalIn: NSRect(x: line.first.x - 1.8, y: line.first.y - 1.8, width: 3.6, height: 3.6)).fill()
            } else { line.path.stroke() }
            NSGraphicsContext.restoreGraphicsState()
        }
    }
    func pngData() -> Data? {
        if let background {
            guard bounds.width > 0, bounds.height > 0,
                let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:background.width,
                    pixelsHigh:background.height,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,
                    isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0),
                let context = NSGraphicsContext(bitmapImageRep:bitmap) else { return nil }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            let cg = context.cgContext
            cg.draw(background,in:CGRect(x:0,y:0,width:background.width,height:background.height))
            cg.scaleBy(x:CGFloat(background.width)/bounds.width,y:CGFloat(background.height)/bounds.height)
            paint()
            NSGraphicsContext.restoreGraphicsState()
            return bitmap.representation(using:.png,properties:[:])
        }
        guard !lines.isEmpty else { return nil }
        let image = NSImage(size: bounds.size)
        image.lockFocus()
        paint()
        image.unlockFocus()
        guard let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
              let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
        return png
    }
    func copyPNG() -> Bool {
        guard let png = pngData() else { return false }
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setData(png, forType: .png)
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
        if let background { NSGraphicsContext.current?.cgContext.draw(background,in:bounds) }
        if preview {
            NSColor(srgbRed: 0.945, green: 0.96, blue: 0.985, alpha: 1).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 18, yRadius: 18).fill()
            NSColor(srgbRed: 0.77, green: 0.82, blue: 0.90, alpha: 1).setFill()
            for ix in 0...20 {
                for iy in 0...12 {
                    let x = area.minX + Double(ix) * area.width / 20
                    let y = area.minY + Double(iy) * area.height / 12
                    NSBezierPath(ovalIn: NSRect(x:x-0.9,y:y-0.9,width:1.8,height:1.8)).fill()
                }
            }
        }
        paint()
        if let region, showBoundary { Self.drawGuide(region,selecting:false) }
        NSGraphicsContext.saveGraphicsState()
        if let region { NSBezierPath(rect:region).addClip() }
        if let target {
            let p = map(target)
            NSColor.white.setStroke()
            let ring = NSBezierPath(ovalIn:NSRect(x:p.x-8,y:p.y-8,width:16,height:16))
            ring.lineWidth = 5
            ring.stroke()
            tint.setStroke()
            ring.lineWidth = 3
            ring.stroke()
        }
        if let projection { paintProjection(projection) }
        NSGraphicsContext.restoreGraphicsState()
        if preview, let p = lastPoint {
            NSColor.systemBlue.setFill()
            NSBezierPath(ovalIn:NSRect(x:p.x-4,y:p.y-4,width:8,height:8)).fill()
        }
    }
}

// Two separated samples are used as explicit endpoints. A dropout during a
// long freehand stroke is never silently converted to a line.
enum Tool: Int, CaseIterable {
    case pen, segment, ellipse, arrow, stamp
    var title: String {
        switch self {
        case .pen: return "自由书写"
        case .segment: return "两点直线"
        case .ellipse: return "两点圈选"
        case .stamp: return "单点画圈"
        case .arrow: return "两点箭头"
        }
    }
}
struct TapDetector {
    var samples = [Reading]()
    var lastSeen = -1.0
    var first: CGPoint?
    mutating func sample(_ reading: Reading) {
        lastSeen = reading.time
        if samples.count < 36 { samples.append(reading) }
    }
    mutating func finish(at time: Double) -> CGPoint? {
        guard time - lastSeen >= 0.22 && !samples.isEmpty else { return nil }
        defer { samples.removeAll(keepingCapacity:true) }
        return estimate
    }
    var estimate: CGPoint? {
        guard samples.count >= 3, let peak = samples.map({ $0.force }).max() else { return nil }
        let strong = samples.filter { $0.force >= 0.65 * peak }
        let xs = strong.map { $0.x }.sorted()
        let ys = strong.map { $0.y }.sorted()
        let center = CGPoint(x:xs[xs.count / 2], y:ys[ys.count / 2])
        let nearby = samples.filter { hypot($0.x - center.x, $0.y - center.y) < 0.045 }
        guard nearby.count >= 3 else { return nil }
        return center
    }
}
extension Ink {
    func map(_ point: CGPoint) -> CGPoint {
        CGPoint(x:area.minX + min(1,max(0,point.x)) * area.width, y:area.minY + min(1,max(0,point.y)) * area.height)
    }
    func shape(_ tool:Tool, from start:CGPoint, to end:CGPoint) {
        let path = shapePath(tool,from:start,to:end)
        lines.append(Line(path:path,color:tint,first:map(start),dot:false,clip:region))
        newLine = true
        needsDisplay = true
    }
    func shapePath(_ tool:Tool, from start:CGPoint, to end:CGPoint) -> NSBezierPath {
        let p = map(start), q = map(end)
        let path = NSBezierPath()
        path.lineWidth = 3.6
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        if tool == .stamp {
            path.appendOval(in:NSRect(x:p.x-44,y:p.y-27,width:88,height:54))
        } else if tool == .ellipse {
            let w = max(20,abs(q.x-p.x)), h = max(20,abs(q.y-p.y))
            path.appendOval(in:NSRect(x:(q.x+p.x-w)/2, y:(q.y+p.y-h)/2,width:w,height:h))
        } else {
            path.move(to:p)
            path.line(to:q)
            if tool == .arrow {
                let angle = atan2(q.y - p.y, q.x - p.x)
                let length = min(23, hypot(q.y-p.y,q.x-p.x) * 0.36)
                for offset in [-0.48, 0.48] {
                    path.move(to:q)
                    path.line(to:CGPoint(x:q.x-length*cos(angle+offset), y:q.y-length*sin(angle+offset)))
                }
            }
        }
        return path
    }
}

// Temporary pointer and proposed geometry are composited after permanent ink.
// They are deliberately absent from paint(), the transparent PNG exporter.
struct Projection {
    let point: CGPoint
    let tool: Tool
    let active: Bool
    let time: Double
}
extension Ink {
    func paintProjection(_ projection: Projection) {
        let center = map(projection.point)
        let accent = projection.active ? tint : NSColor(srgbRed:0.015,green:0.67,blue:0.91,alpha:1)
        if projection.tool == .stamp || (projection.tool != .pen && target != nil) {
            let start = projection.tool == .stamp ? projection.point : (target ?? projection.point)
            let outline = shapePath(projection.tool,from:start,to:projection.point)
            NSColor.white.withAlphaComponent(0.82).setStroke()
            outline.lineWidth = 3.5
            outline.stroke()
            accent.setStroke()
            outline.lineWidth = 1.8
            outline.setLineDash([5,4],count:2,phase:0)
            outline.stroke()
        }
        paintPencil(at:center, color:projection.active ? tint : NSColor(srgbRed:0.99,green:0.72,blue:0.18,alpha:1))
    }

    // Local origin is the graphite tip. Flip the shaft near an edge so that
    // its tip remains on the exact measured coordinate.
    private func paintPencil(at tip:CGPoint, color:NSColor) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let transform = NSAffineTransform()
        transform.translateX(by:tip.x,yBy:tip.y)
        transform.scaleX(by:area.maxX-tip.x < 27 ? -1 : 1, yBy:area.maxY-tip.y < 30 ? -1 : 1)
        transform.rotate(byDegrees:49)
        transform.concat()
        let shell = NSBezierPath()
        shell.move(to:.zero)
        shell.line(to:CGPoint(x:7,y:-3.65))
        shell.line(to:CGPoint(x:28,y:-3.65))
        shell.curve(to:CGPoint(x:30.4,y:-1.25),controlPoint1:CGPoint(x:29.5,y:-3.65),controlPoint2:CGPoint(x:30.4,y:-2.75))
        shell.line(to:CGPoint(x:30.4,y:1.25))
        shell.curve(to:CGPoint(x:28,y:3.65),controlPoint1:CGPoint(x:30.4,y:2.75),controlPoint2:CGPoint(x:29.5,y:3.65))
        shell.line(to:CGPoint(x:7,y:3.65))
        shell.close()
        shell.lineJoinStyle = .round
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = .black.withAlphaComponent(0.36)
        shadow.shadowOffset = NSSize(width:0,height:-1)
        shadow.shadowBlurRadius = 2
        shadow.set()
        NSColor.white.set()
        shell.lineWidth = 3.2
        shell.stroke()
        shell.fill()
        NSGraphicsContext.restoreGraphicsState()
        let graphite = NSColor(srgbRed:0.115,green:0.13,blue:0.17,alpha:1)
        NSGraphicsContext.saveGraphicsState()
        shell.addClip()
        NSColor(srgbRed:1,green:0.85,blue:0.65,alpha:1).setFill()
        NSRect(x:0,y:-4,width:8,height:8).fill()
        graphite.setFill()
        NSRect(x:0,y:-4,width:3.25,height:8).fill()
        color.setFill()
        NSRect(x:7,y:-4,width:16,height:8).fill()
        NSColor.white.withAlphaComponent(0.48).setFill()
        NSRect(x:7,y:1,width:16,height:1.55).fill()
        NSColor.black.withAlphaComponent(0.19).setFill()
        NSRect(x:7,y:-4,width:16,height:2.3).fill()
        graphite.setFill()
        NSRect(x:23,y:-4,width:3,height:8).fill()
        NSColor.white.withAlphaComponent(0.75).setFill()
        NSRect(x:24,y:-4,width:1,height:8).fill()
        NSColor(srgbRed:1,green:0.49,blue:0.48,alpha:1).setFill()
        NSRect(x:26,y:-4,width:5,height:8).fill()
        NSGraphicsContext.restoreGraphicsState()
        graphite.setStroke()
        shell.lineWidth = 1.1
        shell.stroke()
    }
}
