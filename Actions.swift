import AppKit
import Carbon.HIToolbox
import UniformTypeIdentifiers

// Reserve one shortcut while running. No keyboard monitoring or injection.
final class Shortcut {
    private var key: EventHotKeyRef?
    private var listener: EventHandlerRef?
    private let signature: UInt32 = 0x5050534C
    private(set) var keyCode = UInt16(kVK_ANSI_P)
    var keyName: String { keyCode == UInt16(kVK_ANSI_R) ? "R" : "P" }
    func register() -> Bool {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            guard let event, GetEventParameter(event, EventParamName(kEventParamDirectObject),
                  EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x5050534C, id.id == 1 else { return OSStatus(eventNotHandledErr) }
            DispatchQueue.main.async { Solo.shared.toggleOverlay() }
            return noErr
        },1,&spec,nil,&listener)
        guard status == noErr else { return false }
        let hotkey = EventHotKeyID(signature:signature,id:1)
        let previous = ["local.pencilpad.solo","local.pencilpad.solo.projection","local.pencilpad.solo.markup"]
        let occupied = previous.contains { !NSRunningApplication.runningApplications(withBundleIdentifier:$0).isEmpty }
        let candidates = occupied ? [kVK_ANSI_R] : [kVK_ANSI_P,kVK_ANSI_R]
        for code in candidates {
            if RegisterEventHotKey(UInt32(code), UInt32(controlKey | optionKey),
                                   hotkey,GetApplicationEventTarget(),0,&key) == noErr {
                keyCode = UInt16(code)
                return true
            }
        }
        return false
    }
    deinit {
        if let key { UnregisterEventHotKey(key) }
        if let listener { RemoveEventHandler(listener) }
    }
}

extension Solo {
    func toggleOverlay() {
        guard !saving, !measuring, now - lastShortcut > 0.25 else { return }
        lastShortcut = now
        if picker != nil { finishRegion(nil); return }
        if overlay == nil { displayInk(on:pickedScreen(),picture:false) }
        else { closeOverlay(returnHome:editingPicture || NSApp.isActive) }
    }

    func buildHome() {
        win.contentView = home
        label(home,"屏幕批注",NSMakeRect(32,390,368,50),30,.bold)
        label(home,hasShortcut ? "随时按 ⌃⌥\(shortcut.keyName) 开始或收起" : "快捷键已被占用，请用下方按钮",NSMakeRect(408,394,284,33),14,.medium,.secondaryLabelColor).alignment = .right
        label(home,"在其他应用上方直接标记，或打开截图，把笔迹和原图一起保存。",NSMakeRect(34,350,660,34),16,.regular,.secondaryLabelColor)
        let tools: [(Tool,String,String)] = [
            (.stamp,"circle.dashed","点一下，抬笔后标出重点"),
            (.arrow,"arrow.up.right","先点起点，再点箭头所指处"),
            (.pen,"pencil.tip","适合短笔画，长线可能断开")
        ]
        for (i,entry) in tools.enumerated() {
            let x = 32.0 + 224.0 * Double(i)
            let box = NSBox(frame:NSMakeRect(x,162,210,168))
            box.boxType = .custom
            box.cornerRadius = 16
            box.borderWidth = 1
            box.borderColor = .separatorColor
            box.fillColor = .controlBackgroundColor
            box.contentViewMargins = .zero
            home.addSubview(box)
            let icon = NSImageView(frame:NSMakeRect(x+87,270,36,36))
            icon.image = NSImage(systemSymbolName:entry.1,accessibilityDescription:nil)
            icon.symbolConfiguration = .init(pointSize:28,weight:.medium)
            icon.contentTintColor = .systemBlue
            home.addSubview(icon)
            label(home,entry.2,NSMakeRect(x+4,224,202,30),13,.regular,.secondaryLabelColor).alignment = .center
            let launch = button(home,entry.0.title, #selector(startTool(_:)), NSMakeRect(x+20,177,170,38))
            launch.tag = entry.0.rawValue
            launch.controlSize = .large
            if i == 0 { launch.keyEquivalent = "\r" }
        }
        _ = button(home,"打开截图…   ⌘O",#selector(openPicture),NSMakeRect(26,108,164,39))
        _ = button(home,"粘贴截图   ⌘V",#selector(pastePicture),NSMakeRect(192,108,158,39))
        resumePicture = button(home,"继续截图",#selector(openDraft),NSMakeRect(351,108,114,39))
        resumePicture.isHidden = true
        label(home,"⌃⇧⌘4  截取区域到剪贴板",NSMakeRect(468,112,220,25),13,.regular,.secondaryLabelColor).alignment = .right
        homeNote = label(home,"点「框选书写区」，用手指或鼠标拖出矩形，整块触控板就会映射到框内。",NSMakeRect(34,73,660,25),13,.regular,.secondaryLabelColor)
        label(home,"落笔阈值",NSMakeRect(34,38,90,21),13,.medium,.secondaryLabelColor)
        homePressure = NSPopUpButton(frame:NSMakeRect(101,34,120,32))
        homePressure.addItems(withTitles:choose.itemTitles)
        homePressure.selectItem(at:choose.indexOfSelectedItem)
        homePressure.target = self
        homePressure.action = #selector(changePressure(_:))
        home.addSubview(homePressure)
        projectionButton = makeProjectionButton(NSMakeRect(252,34,125,32))
        home.addSubview(projectionButton)
        let regionButton = button(home,"框选书写区",#selector(startRegion),NSMakeRect(393,30,150,38))
        regionButton.bezelColor = .systemBlue
        _ = button(home,"信号检测",#selector(showDiagnostic),NSMakeRect(565,30,130,38))
    }

    @objc func startTool(_ sender:NSButton) {
        tool = Tool(rawValue:sender.tag) ?? .stamp
        mark()
    }
    @objc func changePressure(_ sender:NSPopUpButton) {
        choose.selectItem(at:sender.indexOfSelectedItem)
        homePressure.selectItem(at:sender.indexOfSelectedItem)
    }
    @objc func showDiagnostic() {
        win.contentView = diagnostic
    }
    @objc func showHome() {
        if measuring { test() }
        homePressure.selectItem(at:choose.indexOfSelectedItem)
        win.contentView = home
    }
    func showMessage(_ message:String) {
        status.stringValue = message
        flashUntil = now + 1.6
    }
    @objc func saveInk() {
        guard !saving else { return }
        guard let data = ink.pngData() else { showMessage("还没有笔迹"); return }
        saving = true
        cancelPoint()
        let chooser = NSSavePanel()
        chooser.allowedContentTypes = [.png]
        chooser.nameFieldStringValue = editingPicture ? "截图批注.png" : "屏幕批注.png"
        chooser.title = editingPicture ? "另存带批注的截图" : "保存透明笔迹"
        chooser.message = editingPicture ? "保留原图像素尺寸，合并截图与批注。" : "仅保存墨迹，不含下方的网页或文档。"
        bar?.orderOut(nil)
        overlay?.orderOut(nil)
        NSApp.activate(ignoringOtherApps:true)
        chooser.begin { [weak self] response in
            guard let self else { return }
            self.saving = false
            self.overlay?.orderFrontRegardless()
            self.bar?.orderFrontRegardless()
            self.track.guardUntil = self.now + 0.3
            if response == .OK, let url = chooser.url {
                do {
                    try data.write(to:url,options:.atomic)
                    self.showMessage("已保存")
                } catch {
                    NSAlert(error:error).runModal()
                }
            }
        }
    }
}
