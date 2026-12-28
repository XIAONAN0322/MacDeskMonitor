import Foundation
import Darwin
import SystemConfiguration
import IOKit

struct Traffic: Sendable {
    var link = "采样中"
    var down: Double?
    var up: Double?
    static func speed(_ rate: Double?) -> (String,String) {
        guard let rate, rate.isFinite, rate >= 0 else {return ("—","")}
        let step = rate >= 999_500_000 ? 3 : rate >= 999_500 ? 2 : rate >= 999.5 ? 1 : 0
        let n = rate / [1,1e3,1e6,1e9][step]
        return (String(format:step == 0 || n>=99.95 ? "%.0f" : (n>=10 ? "%.1f":"%.2f"),n),["B/s","KB/s","MB/s","GB/s"][step])
    }
    static func text(_ rate:Double?) -> String {
        let (n,u)=speed(rate)
        return u.isEmpty ? n:n+" "+u
    }
}

// Use the kernel's 64-bit link counters, never the 32-bit ifaddrs totals.
// Count only active hardware interfaces. Tunnels and loopback would count bytes twice.
struct NetworkMeter {
    struct Counts {
        let index: UInt32
        let rx,tx: UInt64
    }
    private var previous = [String:Counts]()
    private var last = 0.0
    private static let wifi:Set<String> = {
        let interfaces=SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        return Set(interfaces.compactMap {
            guard SCNetworkInterfaceGetInterfaceType($0) == kSCNetworkInterfaceTypeIEEE80211 else {return nil}
            return SCNetworkInterfaceGetBSDName($0) as String?
        })
    }()
    static func hardware(_ name:String)->Bool {
        name.hasPrefix("en") && name.count>2 && name.dropFirst(2).allSatisfy(\.isNumber)
    }
    mutating func read(at now:Double) -> Traffic {
        var first:UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first)==0,let root=first else {return failed()}
        defer {freeifaddrs(root)}
        var links=[String:Counts]()
        var cursor=first
        while let p=cursor {
            let row=p.pointee
            cursor=row.ifa_next
            guard let addr=row.ifa_addr,
                  addr.pointee.sa_family==AF_INET || addr.pointee.sa_family==AF_INET6,
                  row.ifa_flags & UInt32(IFF_UP | IFF_RUNNING) == UInt32(IFF_UP | IFF_RUNNING) else {continue}
            let id=String(cString:row.ifa_name)
            guard Self.hardware(id),links[id]==nil else {continue}
            let index=if_nametoindex(row.ifa_name)
            guard index>0 else {continue}
            var info=ifmibdata()
            var mib:[Int32]=[CTL_NET,PF_LINK,NETLINK_GENERIC,IFMIB_IFDATA,Int32(index),IFDATA_GENERAL]
            var length=MemoryLayout.size(ofValue:info)
            guard sysctl(&mib,6,&info,&length,nil,0)==0,length==MemoryLayout.size(ofValue:info) else {return failed()}
            links[id]=Counts(index:index,rx:info.ifmd_data.ifi_ibytes,tx:info.ifmd_data.ifi_obytes)
        }
        return delta(links,at:now)
    }
    private mutating func failed()->Traffic {
        previous.removeAll()
        return Traffic(link:"不可用")
    }
    mutating func delta(_ links:[String:Counts],at now:Double)->Traffic {
        defer {last=now;previous=links}
        guard !links.isEmpty else {return Traffic(link:"无连接")}
        let link=links.count>1 ? "多网卡" : Self.wifi.contains(links.keys.first!) ? "Wi-Fi":"有线"
        let dt=now-last
        guard dt>0,dt<12,links.count==previous.count else {return Traffic(link:link)}
        var down=0.0,up=0.0
        for (name,v) in links {
            guard let old=previous[name],old.index==v.index,v.rx>=old.rx,v.tx>=old.tx else {return Traffic(link:link)}
            down+=Double(v.rx-old.rx)
            up+=Double(v.tx-old.tx)
        }
        return Traffic(link:link,down:down/dt,up:up/dt)
    }
}

struct Energy: Sendable {
    enum Mode {case unknown, full, adapter, charging, battery}
    var mode = Mode.unknown
    var percent: Int?
    var systemW: Double?
    var batteryW: Double? // Positive flows into the battery, negative flows out.
    var minutes: Int?
    var watts:Double? {systemW ?? batteryW.map(abs)}
    var label:String {
        if systemW != nil {return "整机"}
        if let batteryW {return batteryW>0 ? "充电":batteryW<0 ? "放电":"电池"}
        return "电池"
    }
    var level:String {percent.map{"\($0)%"} ?? "—"}
    var state:String {
        switch mode {
        case .unknown:return "暂无数据"
        case .adapter:return "已接电源"
        case .full:return "已充满"
        case .battery:return "电池供电"
        case .charging:return "充电中"
        }
    }
    var estimate:String? {
        guard let minutes else {return nil}
        let t=minutes<60 ? "\(minutes)分":"\(minutes/60)时"+(minutes%60==0 ? "":"\(minutes%60)分")
        return (mode == .charging ? "充满约":"剩余约")+t
    }
    static func number(_ w:Double?) -> String { w.map{String(format:abs($0)>=100 ? "%.0f":"%.1f",abs($0))} ?? "—" }
    static func text(_ w:Double?) -> String { w == nil ? "—":number(w)+" W" }
    static func parse(_ p:[String:NSNumber],load:Double?) -> Self {
        var result=Energy()
        if let load,load>0,load<500_000 {result.systemW=load/1000}
        guard p["BatteryInstalled"]?.boolValue==true else {return result}
        if let current=p["CurrentCapacity"]?.doubleValue,let max=p["MaxCapacity"]?.doubleValue,
           max>0,current>=0,current<=max { result.percent=Int((100*current/max).rounded()) }
        if let ac=p["ExternalConnected"]?.boolValue {
            result.mode = !ac ? .battery : p["IsCharging"]?.boolValue == true ? .charging :
                p["FullyCharged"]?.boolValue == true ? .full : .adapter
        }
        if let mv=p["Voltage"]?.doubleValue, (1000...30000).contains(mv),
           let ma=(p["InstantAmperage"] ?? p["Amperage"])?.int64Value,(-40000...40000).contains(ma) {
            result.batteryW=mv*Double(ma)/1_000_000
        }
        if result.mode == .battery || result.mode == .charging {
            let key=result.mode == .charging ? "AvgTimeToFull":"AvgTimeToEmpty"
            result.minutes=[p[key],p["TimeRemaining"]].compactMap{$0?.intValue}.first{(1...2880).contains($0)}
        }
        return result
    }
}

final class PowerMeter {
    private var service:io_service_t=0
    private var last = -100.0
    private var cached=Energy()
    private var smc: SMCReader?
    private var retryAfter = 0.0
    // Desktops can expose system watts even with no AppleSmartBattery.
    private func fallbackWatts(at now:Double) -> Double? {
        guard now >= retryAfter else {return nil}
        if smc == nil {smc = SMCReader(keys:["PSTR"])}
        if let watts=smc?.systemWatts() {return watts}
        smc=nil
        retryAfter=now+60
        return nil
    }
    deinit {reset()}
    func reset() {
        if service != 0 {IOObjectRelease(service);service=0}
        last = -100
        smc=nil
        retryAfter=0
    }
    func read(at now:Double,active:Bool)->Energy {
        guard now-last >= (active ? 1.9:4.8) else {return cached}
        last=now
        if service==0 { service=IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching("AppleSmartBattery")) }
        guard service != 0 else {cached=Energy(systemW:fallbackWatts(at:now));return cached}
        func get(_ key:String)->AnyObject? {
            IORegistryEntryCreateCFProperty(service,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue()
        }
        var p=[String:NSNumber]()
        for key in ["BatteryInstalled","CurrentCapacity","MaxCapacity","ExternalConnected","IsCharging","FullyCharged",
                    "InstantAmperage","Amperage","Voltage","AvgTimeToFull","AvgTimeToEmpty","TimeRemaining"] {
            p[key]=get(key) as? NSNumber
        }
        let telemetry=get("PowerTelemetryData") as? NSDictionary
        cached=Energy.parse(p,load:(telemetry?["SystemLoad"] as? NSNumber)?.doubleValue)
        if cached.systemW == nil {cached.systemW=fallbackWatts(at:now)}
        if p.isEmpty && telemetry==nil {IOObjectRelease(service);service=0}
        return cached
    }
}
