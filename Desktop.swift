import AppKit

@MainActor final class MonitorDesk: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    let prefs:UserDefaults
    init(prefs:UserDefaults = .standard) {
        self.prefs=prefs
        super.init()
    }
    let metrics=Metrics()
    private let sampler=MonitorSampler()
    private var alertsEnabled=true
    private var pendingSample: Task<Void,Never>?
    private var reconnectSensor=false
    lazy var card=Card(metrics)
    var panel:NSPanel!
    var bar:NSStatusItem!
    let options=NSMenu()
    let listPanel=MemoryPanel()
    var timer:Timer?
    var interval = 2
    var pinned = false
    var style = 0
    private var skinMenu=NSMenu()
    private(set) var selectedSkin=CardSkin.sunset
    var previewGeneration=0
    var frames=0
    var testing: URL?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args=ProcessInfo.processInfo.arguments
        if let i=args.firstIndex(of:"--verify"),i+1<args.count {
            let dest=URL(fileURLWithPath:args[i+1],isDirectory:true)
            if FileManager.default.isWritableFile(atPath:dest.path){ testing=dest }
        }
        let saved=prefs.integer(forKey:"seconds")
        if [1,2,5].contains(saved) {interval=saved}
        style=prefs.integer(forKey:"style")
        restoreSkin()
        alertsEnabled = !prefs.bool(forKey:"disableCPUWatch")
        card.signals=prefs.bool(forKey:"signalPage")
        card.onFlip={ [weak self] in self?.flipPage() }
        card.onSignal={ [weak self] mode in self?.showSignal(mode) }
        pinned=prefs.bool(forKey:"pinned")
        card.layout=Card.Layout(rawValue:prefs.integer(forKey:"layout")) ?? .narrow
        panel=NSPanel(contentRect:card.bounds,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.title="本机监控"
        panel.isOpaque=false
        panel.backgroundColor = .clear
        panel.isReleasedWhenClosed=false
        panel.hasShadow=true
        panel.hidesOnDeactivate=false
        panel.worksWhenModal=false
        panel.isMovable=true
        panel.isMovableByWindowBackground=false
        panel.collectionBehavior=[.canJoinAllSpaces,.canJoinAllApplications,.stationary,.ignoresCycle,.fullScreenAuxiliary]
        panel.isExcludedFromWindowsMenu=true
        panel.contentView=card
        panel.delegate=self
        options.delegate=self
        options.autoenablesItems=false
        card.showOptions={ [weak self] event in
            guard let self else {return}
            if let event {
                NSMenu.popUpContextMenu(self.options,with:event,for:self.card)
            } else {
                self.options.popUp(positioning:nil,at:.init(x:self.card.bounds.maxX-18,y:self.card.bounds.maxY-12),in:self.card)
            }
        }
        card.changeSkin={ [weak self] step in
            guard let self else {return}
            self.chooseSkin(self.selectedSkin.advanced(by:step))
        }
        card.afterDrag={ [weak self] in
            self?.listPanel.dismiss()
            self?.savePosition()
        }
        card.openRanking={ [weak self] mode in
            guard let self else {return}
            if self.listPanel.visible && self.listPanel.signal==nil && self.listPanel.model.mode==mode {
                self.listPanel.dismiss()
            } else {
                self.listPanel.present(beside:self.panel,dark:self.card.dark,mode:mode)
            }
        }
        card.openActivity={ [weak self] in self?.activity() }
        bar=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        if let button=bar.button {
            let icon=NSImage(systemSymbolName:"waveform.path.ecg",accessibilityDescription:"本机监控")
            icon?.isTemplate=true
            button.image=icon
            if icon == nil {button.title="CPU"}
        }
        bar.menu=options
        updateStyle()
        if let point=prefs.string(forKey:"topLeft") {
            panel.setFrameTopLeftPoint(NSPointFromString(point))
            checkPosition()
        } else if let legacy=prefs.string(forKey:"origin") {
            // v1.0 saved the lower left of the 208 pt tall panel. Keep its top edge stable.
            let point=NSPointFromString(legacy)
            panel.setFrameTopLeftPoint(NSPoint(x:point.x,y:point.y+208))
            checkPosition()
            savePosition()
        } else {homePosition()}
        setLevel()
        panel.orderFrontRegardless()
        NotificationCenter.default.addObserver(self,selector:#selector(checkPosition), name:NSApplication.didChangeScreenParametersNotification,object:nil)
        let wc=NSWorkspace.shared.notificationCenter
        wc.addObserver(self,selector:#selector(sleeping),name:NSWorkspace.screensDidSleepNotification,object:nil)
        wc.addObserver(self,selector:#selector(waking),name:NSWorkspace.screensDidWakeNotification,object:nil)
        wc.addObserver(self,selector:#selector(waking),name:NSWorkspace.didWakeNotification,object:nil)
        wc.addObserver(self,selector:#selector(sleeping),name:NSWorkspace.willSleepNotification,object:nil)
        tick()
        setTimer()
        if testing != nil {
            for delay in [7,18,64] {
                DispatchQueue.main.asyncAfter(deadline:.now()+Double(delay)) { [weak self] in
                    self?.verify("after-"+String(delay))
                    if delay==64 { self?.testing=nil }
                }
            }
        }
    }
    func verify(_ name:String) {
        guard let testing else {return}
        let r=metrics.latest
        let info="signals=\(card.signals) link=\(r.traffic.link) rx=\(Traffic.text(r.traffic.down)) tx=\(Traffic.text(r.traffic.up)) power=\(Energy.text(r.power.watts)) battery=\(r.power.level) watch=\(card.watch.readable) ticks=\(frames) at=\(r.date) layout=\(card.layout) skin=\(card.skin) cpu=\(percentValue(r.cpu))% memory=\(percentValue(r.memFraction))% used=\(gb(r.used)) pressure=\(r.pressure.text) compressed=\(gb(r.compressed)) swap=\(gb(r.swap)) heat=\(r.heatText) average=\(r.temperature?.averageText ?? "—") hottest=\(r.temperature?.hottestText ?? "—") sensors=\(r.temperature?.count ?? 0) interval=\(interval) history=\(metrics.history.count) frame=\(panel.frame) level=\(panel.level.rawValue) visible=\(panel.isVisible) login=\(Login.enabled) app=\(Bundle.main.bundlePath)"
        try? info.write(to:testing.appendingPathComponent(name+".txt"),atomically:true,encoding:.utf8)
        guard name != "initial" else {return}
        card.displayIfNeeded()
        if let bitmap=card.bitmapImageRepForCachingDisplay(in:card.bounds) {
            card.cacheDisplay(in:card.bounds,to:bitmap)
            try? bitmap.representation(using:.png,properties:[:])?.write(to:testing.appendingPathComponent(name+".png"),options:.atomic)
        } else {
            try? card.snapshot(testing.appendingPathComponent(name+".png"))
        }
    }
    @objc func sleeping(){
        listPanel.dismiss()
        timer?.invalidate()
        timer=nil
        pendingSample?.cancel()
        pendingSample=nil
    }
    @objc func waking(){
        pendingSample?.cancel()
        pendingSample=nil
        reconnectSensor=true
        metrics.reset()
        card.apply(WatchResult(monitoring:alertsEnabled))
        tick()
        setTimer()
        checkPosition()
    }
    func setTimer(){
        timer?.invalidate()
        let t=Timer(timeInterval:Double(interval),target:self,selector:#selector(tick),userInfo:nil,repeats:true)
        t.tolerance=Double(interval)*0.1
        RunLoop.main.add(t,forMode:.common)
        timer=t
    }
    @objc func tick(){
        // Never queue a second sensor pass behind a delayed one.
        guard pendingSample == nil else { refresh(nil); return }
        let wake=reconnectSensor
        reconnectSensor=false
        let start=ProcessInfo.processInfo.systemUptime
        let active=card.signals || listPanel.signal?.mode == .power
        let enabled=alertsEnabled
        pendingSample=Task { [weak self,sampler] in
            let result=await sampler.sample(afterWake:wake,active:active,enabled:enabled)
            guard let self, !Task.isCancelled else {return}
            self.pendingSample=nil
            if ProcessInfo.processInfo.systemUptime-start < Double(self.interval) {
                self.refresh(result)
            } else if self.metrics.history.isEmpty {self.refresh(nil)}
        }
    }
    private func refresh(_ result: SignalSample?){
        let temperature=result?.temperature
        frames+=1
        let r=metrics.sample(temperature:temperature,traffic:result?.traffic ?? Traffic(),power:result?.power ?? Energy())
        if let result {card.apply(alertsEnabled ? result.watch:WatchResult())}
        listPanel.temperature=temperature
        if style==2 { updateStyle() }
        card.update()
        listPanel.signal?.refresh()
        let load=r.load.map{String(format:"%.2f",$0)} ?? "—"
        bar.button?.toolTip="Mac · "+Metrics.chip+"\nCPU "+percentValue(r.cpu)+"% · 1 分钟负载 "+load+"\n"+r.thermalDetail+"\n内存 "+gb(r.used)+" · 压力"+r.pressure.text
        if frames==1 {verify("initial")}
    }
    func restoreSkin(){
        if let id=prefs.object(forKey:"cardSkin") as? Int, [5,6,7,9,10,11].contains(id) {
            prefs.set(CardSkin.racing.rawValue,forKey:"cardSkin")
        }
        selectedSkin=(prefs.object(forKey:"cardSkin") as? Int).flatMap(CardSkin.init(rawValue:)) ?? .sunset
        card.skin=selectedSkin
        listPanel.skin=selectedSkin
    }
    func chooseSkin(_ skin:CardSkin){
        selectedSkin=skin
        prefs.set(skin.rawValue,forKey:"cardSkin")
        card.skin=skin
        listPanel.skin=skin
        card.update()
    }
    @objc func setSkin(_ item:NSMenuItem){
        guard let skin=CardSkin(rawValue:item.tag) else {return}
        chooseSkin(skin)
    }
    func menu(_ menu:NSMenu,willHighlight item:NSMenuItem?) {
        guard menu === skinMenu else {return}
        card.skin=item.flatMap {CardSkin(rawValue:$0.tag)} ?? selectedSkin
    }
    func menuDidClose(_ menu:NSMenu) {
        if menu === skinMenu || menu === options {card.skin=selectedSkin}
    }
    func updateStyle(){
        let previous=card.dark
        card.dark=style==0 || (style==2 && NSApp.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua)
        if previous != card.dark {listPanel.setAppearance(dark:card.dark)}
    }
    func setLevel(){
        panel.level=pinned ? .floating:NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopIconWindow))+1)
    }
    @objc func checkPosition(){
        if !NSScreen.screens.contains(where:{$0.visibleFrame.contains(panel.frame)}){homePosition()}
    }
    func windowDidMove(_ notification:Notification) {
        guard let moved=notification.object as? NSPanel, moved === panel, moved.isVisible else {return}
        // performDrag can return before the window reaches its final onscreen position.
        let top=NSPoint(x:moved.frame.minX,y:moved.frame.maxY)
        prefs.set(NSStringFromPoint(top),forKey:"topLeft")
    }
    func savePosition(){
        guard let screen=panel.screen ?? NSScreen.main else {return}
        let vf=screen.visibleFrame
        let f=panel.frame
        let point=NSPoint(x:max(vf.minX,min(vf.maxX-f.width,f.minX)),y:max(vf.minY,min(vf.maxY-f.height,f.minY)))
        panel.setFrameOrigin(point)
        let topLeft=NSPoint(x:point.x,y:point.y+f.height)
        prefs.set(NSStringFromPoint(topLeft),forKey:"topLeft")
        prefs.removeObject(forKey:"origin")
    }
    @objc func homePosition(){
        guard let vf=(NSScreen.screens.first ?? NSScreen.main)?.visibleFrame else {return}
        panel.setFrameTopLeftPoint(NSPoint(x:vf.minX+22,y:vf.maxY-22))
        prefs.removeObject(forKey:"origin")
        prefs.removeObject(forKey:"topLeft")
    }
    @objc func setLayout(_ item:NSMenuItem) {
        guard let layout=Card.Layout(rawValue:item.tag), card.layout != layout else {return}
        let oldFrame=panel.frame
        let vf=panel.screen?.visibleFrame
        let size=layout.dimensions
        var x=oldFrame.minX
        var y=oldFrame.maxY-size.height
        if let vf {
            // Keep the nearest screen edge fixed, also when docked on the right or bottom.
            if oldFrame.midX>vf.midX {x=oldFrame.maxX-size.width}
            if oldFrame.midY<vf.midY {y=oldFrame.minY}
            x=max(vf.minX,min(vf.maxX-size.width,x))
            y=max(vf.minY,min(vf.maxY-size.height,y))
        }
        card.layout=layout
        panel.setFrame(NSRect(origin:NSPoint(x:x,y:y),size:size),display:true)
        card.update()
        prefs.set(layout.rawValue,forKey:"layout")
        savePosition()
    }
    @objc func togglePinned(){
        pinned.toggle();prefs.set(pinned,forKey:"pinned")
        setLevel()
        panel.orderFrontRegardless()
    }
    @objc func temporary(){
        previewGeneration += 1
        let generation=previewGeneration
        panel.level = .floating
        panel.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline:.now()+12) { [weak self] in
            if self?.previewGeneration==generation { self?.setLevel() }
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        temporary()
        return true
    }
    @objc func flipPage() {
        listPanel.dismiss()
        card.signals.toggle()
        prefs.set(card.signals,forKey:"signalPage")
    }
    private func showSignal(_ mode:SignalMode) {
        if listPanel.signal?.mode==mode {listPanel.dismiss();return}
        let detail=SignalDetail(card:card,mode:mode,showCPU:{ [weak self] in
            if self?.card.signals==true {self?.flipPage()}
            self?.showCPU()
        },ignore:{ [weak self] key in
            self?.card.ignore(key)
            self?.listPanel.dismiss()
        })
        listPanel.present(beside:panel,dark:card.dark,signal:detail)
    }
    @objc func toggleWatch() {
        alertsEnabled.toggle()
        prefs.set(!alertsEnabled,forKey:"disableCPUWatch")
        card.apply(WatchResult(monitoring:alertsEnabled))
        card.update()
        listPanel.signal?.refresh()
        Task { [sampler] in await sampler.clearWatch() }
    }
    @objc func showWatch(){showSignal(.watch)}
    @objc func showCPU() {
        listPanel.present(beside:panel,dark:card.dark,mode:.cpu)
    }
    @objc func showMemory() {
        listPanel.present(beside:panel,dark:card.dark)
    }
    @objc func activity(){
        listPanel.dismiss()
        NSWorkspace.shared.open(URL(fileURLWithPath:"/System/Applications/Utilities/Activity Monitor.app"))
    }
    @objc func setInterval(_ item:NSMenuItem){
        interval=item.tag
        prefs.set(interval,forKey:"seconds")
        setTimer()
    }
    @objc func setTheme(_ item:NSMenuItem){
        style=item.tag
        prefs.set(style,forKey:"style")
        updateStyle()
    }
    @objc func changeLogin(){
        do {
            try Login.set(!Login.enabled)
        } catch {
            let alert=NSAlert()
            alert.messageText="无法更改登录项"
            alert.informativeText=error.localizedDescription
            alert.runModal()
        }
    }
    @discardableResult func item(_ title:String,_ action:Selector?,_ check:Bool=false,_ tag:Int=0,in parent:NSMenu?=nil)->NSMenuItem{
        let obj=NSMenuItem(title:title,action:action,keyEquivalent:"")
        obj.target=self
        obj.isEnabled=action != nil
        obj.tag=tag
        obj.state=check ? .on:.off
        (parent ?? options).addItem(obj)
        return obj
    }
    // Both menu surfaces share these links. Nothing polls GitHub in the background.
    enum ReleasePage:Int, CaseIterable {
        case latest, history
        var title:String {self == .latest ? "获取最新版本":"查看更新日志"}
        var url:URL {
            let repo="https://github.com/XIAONAN0322/MacDeskMonitor"
            return URL(string:repo+(self == .latest ? "/releases/latest":"/blob/main/CHANGELOG.md"))!
        }
    }
    var openPage:(URL)->Bool={ NSWorkspace.shared.open($0) }
    @objc func openReleasePage(_ sender:NSMenuItem) {
        guard let page=ReleasePage(rawValue:sender.tag) else {return}
        if !openPage(page.url) {
            let alert=NSAlert()
            alert.messageText="无法打开默认浏览器"
            alert.informativeText="请在浏览器中访问 "+page.url.absoluteString
            alert.runModal()
        }
    }
    func menuNeedsUpdate(_ menu:NSMenu){
        guard menu === options else {return}
        menu.removeAllItems()
        let v=metrics.latest
        let load=v.load.map{String(format:"%.2f",$0)} ?? "—"
        let version=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String
        item("Mac · "+Metrics.chip+" · "+String(Metrics.cores)+" 核"+(version.map{"    v"+$0} ?? ""),nil)
        item("CPU "+percentValue(v.cpu)+"%    1 分钟平均负载 "+load,nil)
        item(v.thermalDetail,nil).toolTip=v.temperature?.hint
        item("内存 "+gb(v.used)+" / "+String(Int(Metrics.total.rounded()))+" GB    压力"+v.pressure.text,nil)
        menu.addItem(.separator())
        item(card.signals ? "翻到 CPU 与内存":"翻到网速与电池",#selector(flipPage))
        item("持续高占用提醒",#selector(toggleWatch),alertsEnabled)
        item("查看进程提醒…",#selector(showWatch))
        item("查看 CPU 占用…",#selector(showCPU))
        item("查看内存占用…",#selector(showMemory))
        item("打开活动监视器",#selector(activity))
        if !pinned {item("显示在最前 12 秒",#selector(temporary))}
        item("始终置顶",#selector(togglePinned),pinned)
        item("移回桌面左上角",#selector(homePosition))
        menu.addItem(.separator())
        skinMenu=NSMenu(title:"界面风格")
        skinMenu.delegate=self
        skinMenu.autoenablesItems=false
        for skin in CardSkin.allCases {
            let row=item(skin.title,#selector(setSkin(_:)),skin==selectedSkin,skin.rawValue,in:skinMenu)
            row.image=NSImage(systemSymbolName:skin.icon,accessibilityDescription:nil)
        }
        let skins=item("界面风格",nil)
        skins.submenu=skinMenu
        skins.isEnabled=true
        let layouts=NSMenu()
        for layout in Card.Layout.allCases {
            let size=layout.dimensions
            item(layout.title+"    "+String(Int(size.width))+" × "+String(Int(size.height)),#selector(setLayout(_:)),card.layout==layout,layout.rawValue,in:layouts)
        }
        let arrangement=item("卡片布局",nil)
        arrangement.submenu=layouts
        arrangement.isEnabled=true
        let times=NSMenu()
        for value in [1,2,5] {item("每 \(value) 秒",#selector(setInterval(_:)),value==interval,value,in:times)}
        let speed=item("刷新间隔",nil)
        speed.submenu=times;speed.isEnabled=true
        let themes=NSMenu()
        for (i,t) in ["深色","浅色","跟随系统"].enumerated(){item(t,#selector(setTheme(_:)),i==style,i,in:themes)}
        let theme=item("外观",nil)
        theme.submenu=themes;theme.isEnabled=true
        item("登录时启动",#selector(changeLogin),Login.enabled)
        menu.addItem(.separator())
        for page in ReleasePage.allCases {
            let link=item(page.title,#selector(openReleasePage(_:)),false,page.rawValue)
            link.image=NSImage(systemSymbolName:page == .latest ? "arrow.down.circle":"doc.text",accessibilityDescription:nil)
            link.toolTip="在浏览器打开 "+page.url.absoluteString
        }
        menu.addItem(.separator())
        item("退出本机监控",#selector(quit))
    }
    @objc func quit(){ NSApp.terminate(nil) }
}

#if !STYLE_TESTS
@main struct Main {
    @MainActor static func main(){
        if CommandLine.arguments.contains("--enable-login") {
            do { try Login.set(true); print(Login.enabled ? "Enabled":"Failed"); exit(Login.enabled ? 0:1) }
            catch { print(error.localizedDescription); exit(1) }
        }
        if CommandLine.arguments.contains("--sample") {
            let m=Metrics(), thermometer=CPUThermometer()
            var network=NetworkMeter(), watch=CPUWatch()
            let power=PowerMeter()
            for i in 0...4 {
                let time=ProcessInfo.processInfo.systemUptime
                let n=network.read(at:time), p=power.read(at:time,active:true)
                let status=watch.read(at:time,enabled:true)
                print(n.link,"rx",Traffic.text(n.down),"tx",Traffic.text(n.up),p.label,Energy.text(p.watts),p.level,p.state,"battery",p.batteryW ?? Double.nan,"watch",status.readable)
                let s=m.sample(temperature:thermometer.read())
                print(i, "CPU",percentValue(s.cpu),s.thermalDetail,"sensors",s.temperature?.count ?? 0,"memory",gb(s.used),"pressure",s.pressure.text,"compressed",gb(s.compressed),"swap",gb(s.swap),"load",s.load ?? -1)
                if i<4 {Thread.sleep(forTimeInterval:1)}
            }
            return
        }
        let app=NSApplication.shared
        let delegate=MonitorDesk()
        app.setActivationPolicy(.accessory)
        app.delegate=delegate
        withExtendedLifetime(delegate){app.run()}
    }
}
#endif
