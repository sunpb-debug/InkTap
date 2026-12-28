import AppKit
import UniformTypeIdentifiers

extension Solo {
    func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.toolTip = "InkTap · 点墨 0.6 · 框选书写"
        item.button?.image = NSImage(systemSymbolName:"rectangle.dashed",accessibilityDescription:"框选书写")
        let menu = NSMenu()
        let entries: [(String, Selector)] = [
            ("切换屏幕批注",#selector(statusToggle)),
            ("框选书写区",#selector(startRegion)),
            ("显示或隐藏选区边框",#selector(toggleBoundary)),
            ("恢复全幅",#selector(clearRegion)),
            ("打开截图…",#selector(openPicture)),
            ("粘贴截图",#selector(pastePicture)),
            ("返回首页",#selector(back))
        ]
        for (title,action) in entries {
            menu.addItem(withTitle:title,action:action,keyEquivalent:"").target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle:"退出 InkTap · 点墨 0.6",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"")
        item.menu = menu
        statusItem = item
    }
    @objc func statusToggle() { toggleOverlay() }
    func pickedScreen() -> NSScreen? {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
    }
    func reactivateOverlay() {
        guard overlay != nil, !saving, !editingPicture, picker == nil else { return }
        overlay?.orderFrontRegardless()
        bar?.orderFrontRegardless()
    }
    func showPictureError(_ message:String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle:"好")
        alert.runModal()
    }
    func preparePicker() -> Bool {
        guard !saving, !measuring else { return false }
        if active { back() }
        NSApp.activate(ignoringOtherApps:true)
        return true
    }
    @objc func openPicture() {
        guard preparePicker() else { return }
        let picker = NSOpenPanel()
        picker.title = "打开需要批注的截图"
        picker.allowedContentTypes = [.png,.jpeg,.tiff,.heic,.webP]
        picker.allowsMultipleSelection = false
        picker.canChooseDirectories = false
        saving = true
        let result = picker.runModal()
        saving = false
        guard result == .OK, let url = picker.url else { return }
        loadPicture(NSImage(contentsOf:url))
    }
    @objc func pastePicture() {
        guard preparePicker() else { return }
        let board = NSPasteboard.general
        let supplied = board.data(forType:.png).flatMap { NSImage(data:$0) } ?? NSImage(pasteboard:board)
        guard let supplied else {
            showPictureError("剪贴板中没有图片。可先按 ⌃⇧⌘4 截取一个区域。")
            return
        }
        loadPicture(supplied)
    }
    func loadPicture(_ supplied:NSImage?) {
        guard let image = supplied?.cgImage(forProposedRect:nil,context:nil,hints:nil),
            image.width > 0, image.height > 0 else {
            showPictureError("未能读取这张图片，请试试 PNG 或 JPEG。")
            return
        }
        if !pictureInk.lines.isEmpty {
            let alert = NSAlert()
            alert.messageText = "替换正在批注的截图？"
            alert.informativeText = "替换会清除上一张截图的临时笔迹。如需保留，请先返回并选择「继续截图」另存。"
            alert.addButton(withTitle:"取消")
            alert.addButton(withTitle:"替换")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        pictureInk.reset()
        pictureInk.region = nil
        pictureInk.background = image
        resumePicture.isHidden = false
        openDraft()
    }
    @objc func openDraft() {
        guard pictureInk.background != nil, !active, !saving else { return }
        if tool == .stamp { tool = .pen }
        displayInk(on:win.screen ?? pickedScreen(),picture:true)
    }
    func setupPictureCanvas(screen:NSScreen, panel:NSPanel) {
        guard let image = pictureInk.background else { return }
        let root = NSView(frame:NSRect(origin:.zero,size:screen.frame.size))
        panel.backgroundColor = NSColor(white:0.07,alpha:0.94)
        panel.ignoresMouseEvents = false
        panel.collectionBehavior = [.fullScreenAuxiliary,.stationary]
        var available = screen.visibleFrame.offsetBy(dx:-screen.frame.minX,dy:-screen.frame.minY).insetBy(dx:24,dy:18)
        available.origin.y += 70
        available.size.height -= 70
        let scale = min(available.width / CGFloat(image.width), available.height / CGFloat(image.height))
        let w = max(1, CGFloat(image.width)*scale)
        let h = max(1, CGFloat(image.height)*scale)
        let size = NSSize(width:w,height:h)
        pictureInk.resizeCanvas(to:size)
        pictureInk.setFrameOrigin(CGPoint(x:available.midX - w/2,y:available.midY - h/2))
        root.addSubview(pictureInk)
        panel.contentView = root
    }
}

extension Ink {
    func resizeCanvas(to size:NSSize) {
        if frame.width > 0, frame.height > 0, size != frame.size {
            let sx = size.width/frame.width, sy = size.height/frame.height
            let transform = AffineTransform(scaleByX:sx,byY:sy)
            func scaled(_ r:NSRect) -> NSRect {
                NSRect(x:r.minX*sx,y:r.minY*sy,width:r.width*sx,height:r.height*sy)
            }
            region = region.map(scaled)
            for i in lines.indices {
                lines[i].clip = lines[i].clip.map(scaled)
                lines[i].first = transform.transform(lines[i].first)
                lines[i].path.transform(using:transform)
                lines[i].path.lineWidth *= min(sx,sy)
            }
        }
        frame = NSRect(origin:.zero,size:size)
        needsDisplay = true
    }
}

extension Solo {
    func verifyPicture() {
        let sample = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:960,pixelsHigh:540,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:sample)
        NSColor.white.setFill()
        NSMakeRect(0,0,960,540).fill()
        NSColor.systemBlue.setFill()
        NSMakeRect(0,0,110,90).fill()
        NSGraphicsContext.restoreGraphicsState()
        pictureInk.background = sample.cgImage
        openDraft()
        precondition(editingPicture && overlay?.isVisible == true && !overlay!.ignoresMouseEvents)
        verifyRegion()
        ink.tint = .red
        ink.shape(.segment,from:CGPoint(x:0.25,y:0.75),to:CGPoint(x:0.75,y:0.75))
        ink.projection = Projection(point:CGPoint(x:0.5,y:0.5),tool:.pen,active:true,time:now)
        let result = NSBitmapImageRep(data:ink.pngData()!)!
        precondition(result.pixelsWide == 960 && result.pixelsHigh == 540)
        func rgb(_ x:Int,_ y:Int) -> NSColor { result.colorAt(x:x,y:y)!.usingColorSpace(.deviceRGB)! }
        precondition(rgb(480,135).greenComponent < 0.45 && rgb(480,135).redComponent > 0.85)
        precondition(rgb(30,510).blueComponent > 0.7 && rgb(30,510).redComponent < 0.5)
        precondition(rgb(480,270).greenComponent > 0.95)
        back()
        precondition(screenInk.lines.isEmpty && pictureInk.lines.count == 1)
        print("Screenshot composite OK, orientation and draft isolation OK")
    }
}
