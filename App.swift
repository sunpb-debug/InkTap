import AppKit

@main
final class Solo: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static let shared = Solo()
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.delegate = shared
        app.run()
    }
    let sensor = Sensor()
    let win = NSWindow(contentRect: NSRect(x:0,y:0,width:724,height:470),
                       styleMask: [.titled,.closable,.miniaturizable], backing:.buffered, defer:false)
    let preview = Ink(frame: NSRect(x:28,y:104,width:412,height:250))
    let screenInk = Ink()
    let pictureInk = Ink()
    var editingPicture = false
    var ink:Ink { editingPicture ? pictureInk : screenInk }
    var resumePicture = NSButton()
    var statusItem: NSStatusItem?
    var spaceToken: NSObjectProtocol?
    var overlay: NSPanel?
    var bar: NSPanel?
    var picker: RegionPanel?
    var resetRegion = NSButton()
    var selectRegion = NSButton()
    var state = NSTextField()
    var guidance = NSTextField()
    var stats = [NSTextField]()
    var status = NSTextField()
    var testing = NSButton()
    var annotate = NSButton()
    var copy = NSButton()
    var choose = NSPopUpButton()
    var timer: Timer?
    var track = Track()
    var active = false
    var measuring = false
    var startTime = 0.0
    var now: Double { ProcessInfo.processInfo.systemUptime }
    var savedReport = ""
    var paused = false
    var epoch = 0
    var lastTouch = -1.0
    var session = 0
    var lastFrame = 0.0
    var retries = [Double]()
    var retryFailed = false
    var taps = TapDetector()
    var tool = Tool.stamp
    var projectionEnabled = true
    var aim = Track(threshold:5)
    var optionHeld = false
    var projectionButton = NSButton()
    let shortcut = Shortcut()
    var hasShortcut = false
    let home = NSView(frame:NSMakeRect(0,0,724,470))
    var diagnostic: NSView!
    var homePressure = NSPopUpButton()
    var homeNote = NSTextField()
    var saving = false
    var activity: NSObjectProtocol?
    var flashUntil = 0.0
    var lastShortcut = -1.0
    var colorIndex = 1
    var reconnect = NSButton()
    @discardableResult
    func label(_ parent: NSView, _ title: String, _ rect: NSRect, _ size: CGFloat,
               _ weight: NSFont.Weight = .regular, _ color: NSColor = .labelColor) -> NSTextField {
        let text = NSTextField(wrappingLabelWithString: title)
        text.frame = rect
        text.font = .systemFont(ofSize:size,weight:weight)
        text.textColor = color
        parent.addSubview(text)
        return text
    }
    func button(_ parent: NSView, _ title: String, _ action: Selector, _ frame: NSRect) -> NSButton {
        let b = NSButton(title:title,target:self,action:action)
        b.frame = frame
        parent.addSubview(b)
        return b
    }
    func menu() {
        let main = NSMenu()
        let item = main.addItem(withTitle:"",action:nil,keyEquivalent:"")
        let app = NSMenu()
        app.addItem(withTitle:"返回批注首页",action:#selector(back),keyEquivalent:"0").target = self
        app.addItem(.separator())
        app.addItem(withTitle:"退出 InkTap · 点墨",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        item.submenu = app
        NSApp.mainMenu = main
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        menu()
        win.title = "InkTap · 点墨  ·  0.6"
        win.isReleasedWhenClosed = false
        win.delegate = self
        let root = win.contentView!
        label(root,"单笔检测",NSMakeRect(28,406,480,40),26,.semibold)
        label(root,"仅用 Apple Pencil Pro 笔尖，手掌和手指保持悬空。",NSMakeRect(29,371,660,28),15,.regular,.secondaryLabelColor)
        preview.preview = true
        root.addSubview(preview)
        state = label(root,"等待测试",NSMakeRect(464,313,247,43),16,.semibold,.systemBlue)
        for (i,name) in ["压力帧","触碰帧","有效点","最长连续","最大位移"].enumerated() {
            let y = 287 - CGFloat(i) * 33
            label(root,name,NSMakeRect(464,y,105,23),14,.regular,.secondaryLabelColor)
            let v = label(root,"—",NSMakeRect(563,y,129,24),15,.medium)
            v.alignment = .right
            v.font = .monospacedDigitSystemFont(ofSize:15,weight:.medium)
            stats.append(v)
        }
        copy = button(root,"复制检测摘要",#selector(copyReport),NSMakeRect(458,99,133,34))
        copy.isEnabled = false
        testing = button(root,"开始检测",#selector(test),NSMakeRect(24,29,131,40))
        testing.keyEquivalent = " "
        testing.bezelColor = .systemBlue
        annotate = button(root,"屏幕批注",#selector(mark),NSMakeRect(157,29,124,40))
        guidance = label(root,"按空格，倒数 4 秒后用正常力度来回画长线和圈，持续 12 秒。左侧会显示实际收到的轨迹。",NSMakeRect(300,19,397,52),13,.regular,.secondaryLabelColor)
        label(root,"落笔阈值",NSMakeRect(515,415,90,23),13,.medium,.secondaryLabelColor)
        choose = NSPopUpButton(frame:NSMakeRect(581,412,116,34))
        choose.addItems(withTitles:["轻 · 8","标准 · 18","稳 · 30"])
        choose.selectItem(at:1)
        reconnect = NSButton(checkboxWithTitle:"断流重连", target:nil, action:nil)
        reconnect.frame = NSMakeRect(392,410,114,32)
        reconnect.state = .off
        reconnect.toolTip = "仅在无压力帧时重启本应用的采样，每次会话最多 8 次。"
        root.addSubview(reconnect)
        root.addSubview(choose)
        diagnostic = root
        choose.target = self
        choose.action = #selector(changePressure(_:))
        _ = button(root,"返回首页",#selector(showHome),NSMakeRect(170,404,115,40))
        hasShortcut = shortcut.register()
        buildHome()
        setupStatusItem()
        spaceToken = NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.activeSpaceDidChangeNotification, object:nil, queue:.main) { [weak self] _ in
            self?.reactivateOverlay()
        }
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] e in
            let mods = e.modifierFlags.intersection([.control,.option,.command,.shift])
            if e.keyCode == self?.shortcut.keyCode && mods == [.control,.option] && self?.hasShortcut == true {
                if !e.isARepeat { self?.toggleOverlay() }
                return nil
            }
            if let self, !self.active, !self.saving, self.win.isKeyWindow, self.win.contentView === self.home, mods == [.command] {
                if e.keyCode == 9 { self.pastePicture(); return nil }
                if e.keyCode == 31 { self.openPicture(); return nil }
            }
            if let self, e.keyCode == 53 && !self.saving {
                if self.picker != nil { self.finishRegion(nil) } else { self.back() }
                return nil
            }
            return e
        }
        NotificationCenter.default.addObserver(self, selector:#selector(screenChanged), name:NSApplication.didChangeScreenParametersNotification, object:nil)
        if CommandLine.arguments.contains("--verify-ui") { verifyUI() }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        if !active && !saving { win.makeKeyAndOrderFront(nil) }
        return true
    }
    func windowWillClose(_ notification:Notification) { NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) { end() }
    func begin(_ delay: Double) -> Bool {
        startTime = now + delay
        retries.removeAll()
        retryFailed = false
        lastFrame = startTime
        aim = Track(threshold:5,origin:startTime)
        optionHeld = false
        track = Track(threshold: [8.0,18.0,30.0][choose.indexOfSelectedItem], origin:startTime)
        epoch += 1
        lastTouch = -1
        session += 1
        do {
            try sensor.start { [weak self] input in self?.consume(input) }
        } catch {
            state.stringValue = "采样失败"
            guidance.stringValue = error.localizedDescription
            homeNote.stringValue = error.localizedDescription
            return false
        }
        active = true
        // Prevent App Nap from delaying delivery if another window is in front.
        activity = ProcessInfo.processInfo.beginActivity(options:[.userInitiatedAllowingIdleSystemSleep],
                                                        reason:"Receive trackpad measurements for annotation")
        timer = Timer.scheduledTimer(withTimeInterval:0.10,repeats:true) { [weak self] _ in self?.tick() }
        return true
    }
    func consume(_ input: Input) {
        guard active, !paused, !saving, picker == nil else { return }
        if case .contacts(let count,let time) = input, count > 0 {
            epoch += 1
            lastTouch = time
            hideProjection()
            taps.samples.removeAll()
        }
        if now < startTime {
            if case .contacts(let count, let time) = input {
                track.touching = count > 0
                if count > 0 { track.guardUntil = time + 0.16 }
            }
            return
        }
        if case .force(let point) = input {
            guard point.time >= startTime, !measuring || point.time < startTime + 12 else { return }
            lastFrame = point.time
            // Capacitive contacts can be delivered just after the force frame.
            let id = epoch, seq = session
            let aiming = !measuring && projectionEnabled && NSEvent.modifierFlags.contains(.option)
            DispatchQueue.main.asyncAfter(deadline:.now() + .milliseconds(32)) { [weak self] in
                guard let self, self.active, seq == self.session, !self.paused, !self.saving, self.picker == nil else { return }
                guard id == self.epoch else {
                    self.track.countFrame(point.time)
                    self.track.blocked += 1
                    return
                }
                self.handlePressure(point, previewOnly:aiming)
            }
        } else { _ = track.accept(input) }
    }
    func hideProjection() {
        ink.projection = nil
        aim.lift()
        optionHeld = false
    }
    func handlePressure(_ point:Reading, previewOnly:Bool) {
        let input = Input.force(point)
        if measuring {
            if let (p, first) = track.accept(input) { preview.add(p,begin:first) }
            return
        }
        guard !track.touching && point.time >= track.guardUntil else {
            hideProjection()
            _ = track.accept(input)
            return
        }
        if previewOnly != optionHeld {
            optionHeld = previewOnly
            track.lift()
            ink.newLine = true
            taps.samples.removeAll()
        }
        let light = projectionEnabled ? aim.accept(input)?.0 : nil
        let drawn = previewOnly ? nil : track.accept(input)
        if let (p,first) = drawn {
            if tool == .pen {
                ink.add(p,begin:first)
            } else {
                flashUntil = 0
                taps.sample(p)
            }
        }
        if projectionEnabled, let p = drawn?.0 ?? light {
            var location = CGPoint(x:p.x,y:p.y)
            if drawn != nil && tool != .pen, let estimate = taps.estimate {
                location = estimate
            }
            ink.projection = Projection(point:location,tool:tool,active:drawn != nil,time:point.time)
        } else if point.force < 2.5 {
            ink.projection = nil
        }
    }
    @objc func changeProjection(_ sender:NSButton) {
        projectionEnabled = sender.state == .on
        projectionButton.state = sender.state
        hideProjection()
        track.lift()
        ink.newLine = true
        epoch += 1
    }
    func makeProjectionButton(_ rect:NSRect) -> NSButton {
        let b = NSButton(checkboxWithTitle:"落笔投影",target:self,action:#selector(changeProjection(_:)))
        b.frame = rect
        b.state = projectionEnabled ? .on : .off
        b.toolTip = "轻触时显示小铅笔，落笔后笔杆变为笔色。先按住 Option 再触板，只预览、不出墨。"
        return b
    }
    func end() {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        timer?.invalidate()
        timer = nil
        if active { sensor.stop() }
        active = false
        session += 1
        measuring = false
        paused = false
        testing.title = "重新检测"
        choose.isEnabled = true
        reconnect.isEnabled = true
        annotate.isEnabled = true
    }
    @objc func test() {
        if measuring {
            end()
            state.stringValue = "检测已取消"
            guidance.stringValue = "按空格可重新开始。"
            return
        }
        guard begin(4) else { return }
        measuring = true
        preview.reset()
        savedReport = ""
        copy.title = "复制检测摘要"
        copy.isEnabled = false
        choose.isEnabled = false
        reconnect.isEnabled = false
        annotate.isEnabled = false
        testing.title = "取消检测"
        tick()
    }
    func tick() {
        if saving || picker != nil { return }
        ink.expireProjection(at:now)
        let t = now - startTime
        if active && !paused && reconnect.state == .on && !retryFailed &&
            now - lastFrame > 0.40 && now - lastTouch > 0.50 && !track.touching &&
            (measuring || track.usable > 0) && retries.count < 8 &&
            t - (retries.last ?? -1.0) > 1.0 && (!measuring || t < 11.5) {
            retries.append((t * 100).rounded() / 100)
            sensor.stop()
            do {
                try sensor.start { [weak self] input in self?.consume(input) }
            } catch {
                retryFailed = true
                back()
                state.stringValue = "采样重连失败"
                guidance.stringValue = error.localizedDescription
                return
            }
        }
        if measuring {
            let values = ["\(track.total)","\(track.contacts)","\(track.usable)",String(format:"%.2f 秒",track.longest),"\(Int(track.span*100))%"]
            for (field,value) in zip(stats,values) { field.stringValue = value }
            if t < 0 {
                state.stringValue = "准备　\(Int(ceil(-t))) 秒"
                guidance.stringValue = "暂时不要碰触控板。倒数结束后再落笔。"
            } else if t < 12 {
                state.stringValue = "画长线和圈　\(Int(ceil(12-t))) 秒"
                guidance.stringValue = "用正常书写力度，来回画满 12 秒。请勿用力戳压触控板。"
            } else {
                state.stringValue = track.verdict
                savedReport = "InkTap · 点墨  •  \(ProcessInfo.processInfo.operatingSystemVersionString)\n\(track.verdict)\nthreshold=\(track.threshold) " + track.summary + "\nreconnect=\(retries)"
                if let path = ProcessInfo.processInfo.environment["SOLO_TEST_SUMMARY"] {
                    try? savedReport.write(toFile:path + "-" + String(Int(Date().timeIntervalSince1970)) + ".txt", atomically:true, encoding:.utf8)
                }
                copy.isEnabled = true
                let span = "每 0.1 秒一格，共 120 格。有压力 \(track.signalSlices.count) 格，有笔迹 \(track.usableSlices.count) 格。"
                guidance.stringValue = span + (track.usable == 0 ? "本轮没有有效笔迹。" : "若断笔，可在屏幕批注里选两点工具。")
                end()
            }
        } else if active {
            if paused { status.stringValue = "已暂停" }
            else if now - lastTouch < 0.25 { status.stringValue = "忽略手指" }
            else if optionHeld && ink.projection != nil { status.stringValue = "只预览" }
            else if ink.projection?.active == false && taps.samples.isEmpty { status.stringValue = "轻触预览" }
            else if tool != .pen {
                if let p = taps.finish(at:now) {
                    if tool == .stamp {
                        ink.shape(.stamp,from:p,to:p)
                        showMessage("已标记")
                    } else if let first = taps.first {
                        if hypot(first.x-p.x,first.y-p.y) > 0.018 {
                            ink.shape(tool,from:first,to:p)
                            taps.first = nil
                            ink.target = nil
                        }
                    } else {
                        taps.first = p
                        ink.target = p
                    }
                }
                if now < flashUntil { return }
                if !taps.samples.isEmpty { status.stringValue = "请抬笔" }
                else if tool == .stamp { status.stringValue = "点一下画圈" }
                else { status.stringValue = taps.first == nil ? "点起点" : "点终点" }
            }
            else if now < flashUntil { return }
            else if now - ink.lastTime < 0.24 { status.stringValue = "正在书写" }
            else { status.stringValue = "等待笔迹" }
        }
    }
    @objc func copyReport() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(savedReport,forType:.string)
        copy.title = "已复制"
    }
    func panel(_ frame: NSRect, _ level: Int) -> NSPanel {
        let p = NSPanel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = NSWindow.Level(rawValue:level)
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary]
        if #available(macOS 13, *) { p.collectionBehavior.insert(.canJoinAllApplications) }
        p.isReleasedWhenClosed = false
        return p
    }
    @objc func mark() {
        displayInk(on:win.screen ?? pickedScreen(),picture:false)
    }
    func displayInk(on requested:NSScreen?,picture:Bool) {
        guard !active, !saving, let screen = requested, begin(0.45) else { return }
        editingPicture = picture
        flashUntil = 0
        let rect = screen.frame
        ink.newLine = true
        let glass = panel(rect,NSWindow.Level.popUpMenu.rawValue - 2)
        glass.hasShadow = false
        glass.ignoresMouseEvents = true
        if picture {
            setupPictureCanvas(screen:screen,panel:glass)
        } else {
            ink.resizeCanvas(to:rect.size)
            glass.contentView = ink
        }
        overlay = glass
        let width = min(1042.0,screen.visibleFrame.width - 12)
        let toolbar = panel(NSMakeRect(screen.visibleFrame.midX-width/2,screen.visibleFrame.minY+16,width,52), NSWindow.Level.popUpMenu.rawValue - 1)
        toolbar.isMovableByWindowBackground = true
        let view = NSVisualEffectView(frame:NSMakeRect(0,0,width,52))
        view.bounds.size = NSSize(width:1042,height:52)
        view.material = .popover
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = 16
        view.layer?.masksToBounds = true
        toolbar.contentView = view
        status = label(view,"等待笔迹",NSMakeRect(18,14,91,23),14,.semibold,.systemBlue)
        let colors = NSPopUpButton(frame:NSMakeRect(100,9,89,34))
        colors.addItems(withTitles:["蓝笔","红笔","黑笔","黄笔"])
        colors.selectItem(at:colorIndex)
        colors.target = self
        colors.action = #selector(changeColor(_:))
        changeColor(colors)
        view.addSubview(colors)
        let titles = ["撤销","清空",picture ? "复制整图" : "复制笔迹",picture ? "另存" : "保存","暂停","返回"]
        let actions = [#selector(undo),#selector(clear),#selector(copyInk),#selector(saveInk),#selector(pause(_:)),#selector(back)]
        let modes = NSPopUpButton(frame:NSMakeRect(191,9,120,34))
        modes.addItems(withTitles:Tool.allCases.map { $0.title })
        modes.selectItem(at:tool.rawValue)
        modes.target = self
        modes.action = #selector(changeTool(_:))
        modes.toolTip = "两点工具：用笔分别点两次，看到起点标记后再点终点。圈选时点矩形的两个对角。"
        view.addSubview(modes)
        var x = 313.0
        for (title,action) in zip(titles,actions) {
            let width = title.hasPrefix("复制") ? 98.0 : 70.0
            _ = button(view,title,action,NSMakeRect(x,9,width,34))
            x += width
        }
        view.addSubview(makeProjectionButton(NSMakeRect(770,10,101,32)))
        addRegionControls(to:view)
        if picture { toolbar.collectionBehavior = [.fullScreenAuxiliary,.stationary] }
        bar = toolbar
        win.orderOut(nil)
        glass.orderFrontRegardless()
        avoidOverlap()
        toolbar.orderFrontRegardless()
    }
    @objc func changeColor(_ sender:NSPopUpButton) {
        ink.newLine = true
        colorIndex = sender.indexOfSelectedItem
        ink.tint = [NSColor.systemBlue,.systemRed,.black,.systemYellow][sender.indexOfSelectedItem]
    }
    func cancelPoint() {
        hideProjection()
        taps = TapDetector()
        ink.target = nil
        ink.newLine = true
        track.lift()
        epoch += 1
    }
    @objc func changeTool(_ sender:NSPopUpButton) {
        cancelPoint()
        flashUntil = 0
        tool = Tool(rawValue:sender.indexOfSelectedItem) ?? .pen
    }
    @objc func undo() {
        if taps.first == nil && taps.samples.isEmpty { ink.undo() }
        cancelPoint()
    }
    @objc func clear() { cancelPoint(); ink.reset() }
    @objc func copyInk() { showMessage(ink.copyPNG() ? "已复制" : "还没有笔迹") }
    @objc func pause(_ sender:NSButton) {
        paused.toggle()
        cancelPoint()
        ink.newLine = true
        track.lift()
        track.touching = false
        track.guardUntil = now + 0.25
        sender.title = paused ? "继续" : "暂停"
    }
    @objc func screenChanged() { if overlay != nil { back() } }
    @objc func back() { closeOverlay(returnHome:true) }
    func closeOverlay(returnHome:Bool) {
        if saving { return }
        if measuring { test(); return }
        picker?.orderOut(nil)
        picker = nil
        if active { end(); cancelPoint() }
        overlay?.orderOut(nil)
        overlay?.contentView = nil
        overlay = nil
        bar?.orderOut(nil)
        bar = nil
        pictureInk.removeFromSuperview()
        editingPicture = false
        showHome()
        if returnHome {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps:true)
        }
    }
    func verifyUI() {
        precondition(win.contentView === home)
        showDiagnostic()
        test()
        precondition(active && measuring)
        test()
        mark()
        precondition(overlay?.isVisible == true && bar?.isVisible == true)
        precondition(ink.window === overlay && bar?.contentView?.subviews.compactMap { $0 as? NSButton }.count ?? 0 >= 6)
        verifyRegion()
        // Replay pressure samples without sending input to other apps.
        let base = now
        func replay(_ f:Double, _ t:Double, _ aiming:Bool) {
            for i in 0..<9 {
                handlePressure(Reading(time:base + t + Double(i)*0.008,x:0.28,y:0.37,force:f),previewOnly:aiming)
            }
        }
        tool = .pen
        replay(9,0,false)
        precondition(ink.projection?.active == false && ink.lines.isEmpty)
        replay(48,0.1,true)
        precondition(ink.projection?.active == false && ink.lines.isEmpty)
        replay(40,0.2,false)
        precondition(ink.projection?.active == true && ink.lines.count == 1)
        ink.expireProjection(at:base+0.6)
        precondition(ink.projection == nil)
        undo()
        precondition(ink.lines.isEmpty)
        projectionButton.state = .off
        changeProjection(projectionButton)
        replay(40,0.7,false)
        precondition(ink.projection == nil && ink.lines.count == 1)
        undo()
        projectionButton.state = .on
        changeProjection(projectionButton)
        print("Preview, Option, pen, timeout, toggle OK")
        // Render a single synthetic press to the actual transparent layer.
        tool = .stamp
        for i in 0..<10 {
            taps.sample(Reading(time:now - 0.45 + 0.01*Double(i),x:0.5,y:0.5,force:45))
        }
        tick()
        precondition(ink.lines.count == 1 && ink.lines[0].path.bounds.width == 88)
        ink.projection = Projection(point:CGPoint(x:0.25,y:0.25),tool:.stamp,active:false,time:now)
        guard let data = ink.pngData(), let image = NSBitmapImageRep(data:data),
              image.hasAlpha, image.pixelsWide >= Int(ink.bounds.width),
              image.colorAt(x:0,y:0)?.alphaComponent == 0 else { fatalError("PNG") }
        precondition(image.colorAt(x:image.pixelsWide/4,y:3*image.pixelsHigh/4)?.alphaComponent == 0)
        let row = image.pixelsHigh / 2
        let opaque = (0..<image.pixelsWide).filter { (image.colorAt(x:$0,y:row)?.alphaComponent ?? 0) > 0.5 }
        precondition(opaque.count >= 4)
        print("PNG OK",image.pixelsWide,image.pixelsHigh)
        undo()
        precondition(ink.lines.isEmpty)
        precondition(overlay?.ignoresMouseEvents == true && overlay!.level.rawValue > NSWindow.Level.statusBar.rawValue)
        back()
        precondition(!active && win.isVisible && win.contentView === home && activity == nil)
        verifyPicture()
        print("UI OK")
        NSApp.terminate(nil)
    }
}
