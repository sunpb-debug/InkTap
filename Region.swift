import AppKit

extension Solo {
    @objc func startRegion() {
        guard !saving, !measuring, picker == nil else { return }
        if !active {
            tool = .pen
            displayInk(on:pickedScreen(),picture:false)
        }
        guard let overlay, overlay.isVisible else { return }
        let frame = overlay.convertToScreen(ink.convert(ink.bounds,to:nil))
        guard frame.width >= 36, frame.height >= 36 else {
            showMessage("画布太小")
            return
        }
        cancelPoint()
        bar?.orderOut(nil)
        let p = RegionPanel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.level = NSWindow.Level(rawValue:NSWindow.Level.popUpMenu.rawValue-1)
        p.collectionBehavior = overlay.collectionBehavior
        p.isReleasedWhenClosed = false
        p.isMovable = false
        let view = RegionPicker(frame:NSRect(origin:.zero,size:frame.size))
        view.complete = { [weak self] rect in self?.finishRegion(rect) }
        p.contentView = view
        // macOS aligns panel edges to whole points. Preserve image coordinates.
        view.bounds = ink.bounds
        picker = p
        p.makeKeyAndOrderFront(nil)
        p.makeFirstResponder(view)
    }
    func finishRegion(_ rect:NSRect?) {
        guard let panel = picker else { return }
        panel.orderOut(nil)
        picker = nil
        cancelPoint()
        track.touching = false
        track.guardUntil = now + 0.22
        if let rect {
            ink.region = rect.intersection(ink.bounds)
            ink.showBoundary = true
            showMessage("已选定区域")
        }
        updateRegionButtons()
        avoidOverlap()
        bar?.orderFrontRegardless()
    }
    @objc func clearRegion() {
        guard active, !measuring, !saving else { return }
        finishRegion(nil)
        cancelPoint()
        ink.region = nil
        updateRegionButtons()
        showMessage(editingPicture ? "整张截图" : "整块屏幕")
    }
    @objc func toggleBoundary() {
        guard active, !measuring, ink.region != nil else { return }
        ink.showBoundary.toggle()
    }
    func updateRegionButtons() {
        resetRegion.isEnabled = ink.region != nil
        selectRegion.title = ink.region == nil ? "框选区域" : "重选区域"
    }
    func avoidOverlap() {
        guard let bar, let overlay, let zone = ink.region, let screen = overlay.screen else { return }
        let selected = overlay.convertToScreen(ink.convert(zone,to:nil)).insetBy(dx:-6,dy:-6)
        guard selected.intersects(bar.frame) else { return }
        let safe = screen.visibleFrame.insetBy(dx:6,dy:10)
        for y in [safe.maxY-bar.frame.height,safe.minY] {
            let rect = NSRect(x:bar.frame.minX,y:y,width:bar.frame.width,height:bar.frame.height)
            if !selected.intersects(rect) { bar.setFrameOrigin(rect.origin); break }
        }
    }
    func addRegionControls(to view:NSView) {
        selectRegion = button(view,"框选区域",#selector(startRegion),NSMakeRect(868,9,99,34))
        selectRegion.toolTip = "用鼠标或手指拖出矩形，将整块触控板映射到框内。"
        resetRegion = button(view,"全幅",#selector(clearRegion),NSMakeRect(967,9,66,34))
        resetRegion.toolTip = "恢复完整画布，保留所有已有笔迹。"
        updateRegionButtons()
    }
}

extension Solo {
    func verifyRegion() {
        let w = ink.bounds.width, h = ink.bounds.height
        let rect = NSRect(x:w/4,y:h/4,width:w/2,height:h/2)
        startRegion()
        precondition(picker?.isVisible == true && bar?.isVisible == false)
        precondition(abs(picker!.contentView!.bounds.width - w) < 0.01 && abs(picker!.contentView!.bounds.height - h) < 0.01)
        finishRegion(rect)
        func matches(_ r:NSRect) -> Bool {
            abs(r.minX - rect.minX) < 0.001 && abs(r.maxX - rect.maxX) < 0.001 &&
            abs(r.minY - rect.minY) < 0.001 && abs(r.maxY - rect.maxY) < 0.001
        }
        precondition(matches(ink.area) && bar?.isVisible == true)
        ink.shape(.segment,from:CGPoint(x:0,y:0.5),to:CGPoint(x:1,y:0.5))
        ink.shape(.stamp,from:CGPoint(x:0,y:0.5),to:.zero)
        startRegion()
        finishRegion(nil)
        precondition(matches(ink.area))
        clearRegion()
        precondition(ink.lines.count == 2 && matches(ink.lines[1].clip!))
        let bitmap = NSBitmapImageRep(data:ink.pngData()!)!
        if !editingPicture {
            let row = bitmap.pixelsHigh/2
            let filled = (0..<bitmap.pixelsWide).filter { (bitmap.colorAt(x:$0,y:row)?.alphaComponent ?? 0) > 0.4 }
            precondition(filled.first! >= bitmap.pixelsWide/4 && filled.last! < bitmap.pixelsWide*3/4)
        } else {
            precondition(bitmap.pixelsWide == 960 && bitmap.pixelsHigh == 540)
            let outside = bitmap.colorAt(x:210,y:270)!.usingColorSpace(.deviceRGB)!
            precondition(outside.greenComponent > 0.85 && outside.redComponent > 0.85)
        }
        ink.reset()
        track.guardUntil = 0
        print(editingPicture ? "Picture region OK" : "Screen region OK")
    }
}
