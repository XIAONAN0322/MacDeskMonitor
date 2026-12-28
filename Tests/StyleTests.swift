import AppKit

// Exercises the real menu, preferences and drawing code off-screen in a private defaults suite.
@main struct StyleTests {
    @MainActor static func main() throws {
        _=NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let id="local.MonitorStyleTests."+UUID().uuidString
        let prefs=UserDefaults(suiteName:id)!
        defer {prefs.removePersistentDomain(forName:id)}
        let desk=MonitorDesk(prefs:prefs)
        let card=desk.card
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(id+".png")
        defer {try? FileManager.default.removeItem(at:file)}
        desk.restoreSkin()
        precondition(desk.selectedSkin == .sunset)
        prefs.set(Int.max,forKey:"cardSkin")
        desk.restoreSkin()
        precondition(card.skin == .sunset)
        for id in [5,6,7,8,9,10,11] {
            prefs.set(id,forKey:"cardSkin")
            desk.restoreSkin()
            precondition(desk.selectedSkin == .racing && prefs.integer(forKey:"cardSkin")==8)
        }
        prefs.set(3,forKey:"cardSkin")
        desk.restoreSkin()
        precondition(desk.selectedSkin == .terminal)
        prefs.set(1,forKey:"seconds")
        prefs.set(1,forKey:"layout")
        prefs.set(2,forKey:"style")
        let now=Date()
        func reading(_ age:Double,_ load:Double,_ ram:Double)->Reading {
            let total=ProcessInfo.processInfo.physicalMemory
            let m=MemoryBreakdown(total:total,internalBytes:UInt64(Double(total)*ram),purgeable:0,wired:0,compressed:0)
            return Reading(date:now.addingTimeInterval(-age),
                           distribution:CPUDistribution(user:load,system:0,idle:1-load),memory:m)
        }
        let samples=[reading(61,1,1),reading(60,0.875,0.25),reading(1,0.5,0.75),reading(0,0.25,0.5)]
        precondition(minutePeak(samples,cpu:true)==0.875 && minutePeak(samples,cpu:false)==0.75)
        let expired=samples+[reading(-1,0.125,0.125)]
        precondition(minutePeak(expired,cpu:true)==0.5 && minutePeak(expired,cpu:false)==0.75)
        precondition(minutePeak([],cpu:true)==nil && minutePeak([Reading()],cpu:false)==nil)
        precondition(minutePeak([reading(0,0,0)],cpu:true)==0)
        var scroll=StyleScroll()
        precondition(scroll.step(x:0,y:-5,precise:true,phase:.began,time:1)==nil)
        precondition(scroll.step(x:0,y:-11,precise:true,phase:.changed,time:1.05)==1)
        precondition(scroll.step(x:0,y:-60,precise:true,phase:.changed,time:1.09)==nil)
        precondition(scroll.step(x:0,y:0,precise:true,phase:.ended,time:1.2)==nil)
        precondition(scroll.step(x:0,y:23,precise:true,phase:.began,time:1.32) == -1)
        precondition(scroll.step(x:40,y:-10,precise:true,phase:.began,time:1.45)==nil)
        precondition(scroll.step(x:0,y:-1,precise:false,phase:[],time:2)==1)
        precondition(scroll.step(x:0,y:-1,precise:false,phase:[],time:2.06)==nil)
        precondition(scroll.step(x:0,y:1,precise:false,phase:[],time:2.32) == -1)
        for dark in [true,false] {
            let colors=TemperatureBand.allCases.map { $0.ink(dark:dark) }
            precondition(Set(colors).count==4)
        }
        let skins=CardSkin.allCases
        precondition(skins.count==10 && Set(skins.map(\.title)).count==10)
        for (i,skin) in skins.enumerated() {
            precondition(skin.advanced(by:-1) == skins[(i+skins.count-1)%skins.count])
            precondition(skin.advanced(by:1) == skins[(i+1)%skins.count])
            precondition(skin.advanced(by:skins.count) == skin)
        }
        precondition(skins == [.classic,.sunset,.dials,.terminal,.paper,.racing,.blade,.needle,.turbine,.peak])
        precondition(skins.map(\.rawValue)==[0,1,2,3,4,8,12,13,14,15])
        try card.snapshot(file)
        let metrics=desk.metrics
        metrics.sample()
        card.update()
        precondition(!card.health(true).contains("°C") && card.health(true).contains("热状态"))
        Thread.sleep(forTimeInterval:0.15)
        metrics.sample(temperature:CPUTemperature([100,110]))
        card.update()
        precondition(card.health(true).hasPrefix("105°C") && !card.health(false).contains("°C"))
        precondition(card.toolTip?.contains("最热 110°C")==true)
        precondition((card.accessibilityValue() as? String)?.contains("105°C")==true)
        desk.menuNeedsUpdate(desk.options)
        precondition(desk.options.items.contains { $0.title.contains("平均 105°C") && $0.title.contains("最热 110°C") })
        var opened=[String]()
        desk.openPage={opened.append($0.absoluteString);return true}
        for title in ["获取最新版本","查看更新日志"] {
            let index=desk.options.indexOfItem(withTitle:title)
            precondition(index>=0 && desk.options.item(at:index)?.isEnabled==true)
            desk.options.performActionForItem(at:index)
        }
        precondition(opened==["https://github.com/XIAONAN0322/MacDeskMonitor/releases/latest",
                              "https://github.com/XIAONAN0322/MacDeskMonitor/blob/main/CHANGELOG.md"])
        print("菜单仅在点击时请求浏览器打开正式版和更新日志")
        var hits=[Ranking]()
        card.openRanking={ hits.append($0) }
        for layout in Card.Layout.allCases {
            card.layout=layout
            for dark in [true,false] {
                card.dark=dark
                var images=Set<Data>()
                for skin in CardSkin.allCases {
                    desk.menuNeedsUpdate(desk.options)
                    let menu=desk.options.item(withTitle:"界面风格")!.submenu!
                    let selected=menu.items.filter{$0.state == .on}
                    precondition(menu.numberOfItems==skins.count && selected.count==1 && selected[0].tag==desk.selectedSkin.rawValue)
                    let index=menu.indexOfItem(withTitle:skin.title)
                    let row=menu.item(at:index)!
                    precondition(row.isEnabled && row.target === desk && row.image != nil,skin.title)
                    let old=desk.selectedSkin
                    desk.menu(menu,willHighlight:row)
                    precondition(card.skin==skin && desk.selectedSkin==old)
                    desk.menuDidClose(menu)
                    precondition(card.skin==old)
                    menu.performActionForItem(at:index)
                    precondition(card.skin==skin && desk.listPanel.skin==skin)
                    let other=MonitorDesk(prefs:prefs)
                    other.restoreSkin()
                    precondition(other.selectedSkin==skin)
                    precondition(card.dark==dark && card.layout==layout && card.bounds.size==layout.dimensions)
                    precondition(metrics.history.count==2)
                    let vertical=layout == .narrow || skin == .paper || skin == .racing || skin == .peak
                    precondition(card.ranking(at:NSPoint(x:20,y:22)) == .cpu)
                    precondition(card.ranking(at:vertical ? NSPoint(x:20,y:78):NSPoint(x:194,y:37)) == .memory)
                    precondition(card.ranking(at:NSPoint(x:30,y:card.bounds.height-18)) == nil)
                    precondition(!card.cpuArea.intersects(card.memoryArea))
                    for area in [card.cpuArea,card.memoryArea] {
                        precondition(card.bounds.contains(area))
                        precondition(card.ranking(at:.init(x:area.maxX-1,y:area.midY)) == (area==card.cpuArea ? .cpu:.memory))
                    }
                    let buttons=card.accessibilityChildren() as! [NSAccessibilityElement]
                    precondition(buttons.count==4)
                    hits.removeAll()
                    for button in buttons.prefix(2) {precondition(button.accessibilityPerformPress())}
                    precondition(hits == [.cpu,.memory])
                    try card.snapshot(file)
                    let bytes=try Data(contentsOf:file)
                    precondition(bytes.count>2000)
                    images.insert(bytes)
                }
                precondition(images.count==skins.count)
            }
        }
        precondition(prefs.integer(forKey:"seconds")==1 && prefs.integer(forKey:"layout")==1 && prefs.integer(forKey:"style")==2)
        try SignalTests.run(desk,file:file)
        precondition(opened.count==2)
        print("10 套风格 × 2 种布局 × 深浅色，菜单预览与取消、选中、偏好恢复、滚动和点击区测试通过")
    }
}
