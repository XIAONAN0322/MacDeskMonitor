import AppKit

enum SignalTests {
    @MainActor static func run(_ desk:MonitorDesk,file:URL) throws {
        var meter=NetworkMeter()
        precondition(NetworkMeter.hardware("en0") && NetworkMeter.hardware("en12"))
        for name in ["lo0","utun1","bridge0","awdl0","en","en1x"] {precondition(!NetworkMeter.hardware(name))}
        let first=NetworkMeter.Counts(index:14,rx:90_000_000_000,tx:12_000_000_000)
        let next=NetworkMeter.Counts(index:14,rx:first.rx+4_000_000,tx:first.tx+400)
        precondition(meter.delta(["en0":first],at:5).down==nil)
        let diff=meter.delta(["en0":next],at:7)
        precondition(diff.down==2_000_000 && diff.up==200)
        precondition(meter.delta(["en0":first],at:8).down==nil)
        precondition(meter.delta(["en1":next],at:9).up==nil)
        precondition(meter.delta(["en1":next],at:35).up==nil)
        precondition(meter.delta(["en1":next],at:36).up==0)
        precondition(meter.delta([:],at:37).down==nil)
        precondition(Traffic.text(nil)=="—" && Traffic.text(2_500_000)=="2.50 MB/s")
        var battery:[String:NSNumber]=["BatteryInstalled":true,"Voltage":12000,"InstantAmperage":-1050,
            "ExternalConnected":false,"CurrentCapacity":78,"MaxCapacity":100,"AvgTimeToEmpty":252]
        let p=Energy.parse(battery,load:12550)
        precondition(p.mode == .battery && p.batteryW == -12.6 && p.systemW == 12.55 && p.estimate=="剩余约4时12分")
        battery["ExternalConnected"]=true
        battery["InstantAmperage"]=2000
        battery["IsCharging"]=true
        battery["AvgTimeToFull"]=38
        let charge=Energy.parse(battery,load:nil)
        precondition(charge.mode == .charging && charge.watts==24 && charge.label=="充电" && charge.estimate=="充满约38分")
        battery["IsCharging"]=false
        battery["FullyCharged"]=true
        battery["InstantAmperage"]=0
        battery["TimeRemaining"]=65535
        let full=Energy.parse(battery,load:16300)
        precondition(full.mode == .full && full.estimate==nil && full.watts==16.3 && full.batteryW==0)
        precondition(Energy.parse([:],load:-1).watts==nil)
        battery["ExternalConnected"]=false
        battery["AvgTimeToEmpty"]=65535
        battery["Voltage"]=0
        let invalid=Energy.parse(battery,load:Double.nan)
        precondition(invalid.estimate==nil && invalid.watts==nil)
        var cpu=CPUWatch()
        func sample(_ n:Int,_ start:UInt64=2,_ pct:Int=24)->WatchResult {
            var raw=rusage_info_v2()
            raw.ri_proc_start_abstime=start
            raw.ri_user_time=UInt64(n*Metrics.cores*pct)
            return cpu.accept([987654:CPUSample(raw,instant:UInt64(n*100))],at:Double(n*10))
        }
        for t in 0...17 {precondition(sample(t).incidents.isEmpty)}
        let result=sample(18)
        let hit=result.incidents[0]
        precondition(hit.duration==180 && hit.share==0.24 && hit.values.count==18)
        let card=desk.card
        card.apply(result)
        precondition(card.showsAlert && !card.signals)
        card.ignore(hit.key)
        card.apply(sample(19))
        precondition(card.hasIgnored && !card.showsAlert)
        card.ignore(nil)
        precondition(card.incident != nil)
        card.ignore(hit.key)
        card.apply(sample(20,3))
        precondition(!card.hasIgnored && card.incident==nil)
        for t in 21...37 {precondition(sample(t,3).incidents.isEmpty)}
        precondition(sample(38,3).incidents.count==1)
        precondition(sample(39,3,20).incidents.isEmpty)
        precondition(!sample(41,3).ready)
        precondition(!cpu.read(at:450,enabled:false).monitoring)
        let h=desk.metrics
        var seen=0,choices=[SignalMode]()
        card.onFlip={desk.flipPage()}
        card.onSignal={choices.append($0)}
        for test in 0...3 {
            let traffic=[diff,Traffic(link:"多网卡",down:999_000_000,up:999_000_000),Traffic(),diff][test]
            h.sample(traffic:traffic,power:[p,charge,Energy(),full][test])
            card.apply(test==0 ? result:WatchResult(monitoring:true,ready:true))
            for layout in Card.Layout.allCases {
                card.layout=layout
                for dark in [true,false] {
                    card.dark=dark
                    var images=Set<Data>()
                    for skin in CardSkin.allCases {
                        card.skin=skin
                        card.signals=true
                        precondition(card.showsAlert && !card.alertArea.intersects(card.pagerArea))
                        precondition(!card.pagerArea.intersects(card.menuArea))
                        precondition(!card.pagerArea.intersects(card.memoryArea))
                        precondition(!card.alertArea.intersects(card.memoryArea))
                        let buttons=card.accessibilityChildren() as! [NSAccessibilityElement]
                        precondition(buttons.count==5)
                        choices.removeAll()
                        for button in buttons.prefix(3) {precondition(button.accessibilityPerformPress())}
                        precondition(choices == [.network,.power,.watch])
                        try card.snapshot(file)
                        images.insert(try Data(contentsOf:file))
                        precondition(buttons[3].accessibilityPerformPress())
                        precondition(!card.signals)
                        seen+=1
                    }
                    precondition(images.count==10)
                }
            }
        }
        card.onFlip=nil;card.onSignal=nil
        print("双页测试通过，网卡和电量回退、180 秒阈值、忽略与恢复、进程重启、采样中断、翻页与点击区，第二页渲染",seen,"组")
    }
}
