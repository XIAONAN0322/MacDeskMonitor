import Darwin
import Foundation

struct Counters {
    let user: UInt32, system: UInt32, idle: UInt32, nice: UInt32
    func distribution(since last: Self) -> CPUDistribution? {
        let active = UInt64(user &- last.user) + UInt64(system &- last.system) + UInt64(nice &- last.nice)
        let total = active + UInt64(idle &- last.idle)
        guard total > 0 else { return nil }
        let kernel = UInt64(system &- last.system)
        return CPUDistribution(user:Double(active-kernel)/Double(total),
                               system:Double(kernel)/Double(total),
                               idle:Double(total-active)/Double(total))
    }
}
struct CPUDistribution {
    let user: Double, system: Double, idle: Double
    var busy: Double { user + system }
}
enum Pressure: Int {
    case unknown = 0, normal = 1, warning = 2, critical = 4
    var text: String {
        switch self { case .normal: return "正常"; case .warning: return "偏高"; case .critical: return "高"; case .unknown: return "未知" }
    }
}
// All four segments come from a single host_statistics64 sample, in bytes.
// The residual includes reclaimable cache. It is not the count of free pages.
struct MemoryBreakdown {
    let total:UInt64
    let app:UInt64
    let wired:UInt64
    let compressed:UInt64
    var used:UInt64 {app + wired + compressed}
    var remaining:UInt64 {total - used}

    init(total:UInt64, internalBytes:UInt64, purgeable:UInt64, wired:UInt64, compressed:UInt64) {
        self.total=total
        self.wired=min(wired,total)
        self.compressed=min(compressed,total-self.wired)
        let active=internalBytes-min(internalBytes,purgeable)
        app=min(active,total-self.wired-self.compressed)
    }
}

struct Reading {
    var date = Date()
    var distribution: CPUDistribution?
    var cpu: Double? { distribution?.busy }
    var memory: MemoryBreakdown?
    var used: Double? { memory.map{Double($0.used)/Metrics.giB} }
    var compressed: Double? { memory.map{Double($0.compressed)/Metrics.giB} }
    var swap: Double?
    var pressure = Pressure.unknown
    var load: Double?
    var heat = ProcessInfo.ThermalState.nominal
    var temperature: CPUTemperature?
    var traffic=Traffic()
    var power=Energy()
    var heatLabel: String {
        guard let temperature else { return "热状态"+heatText }
        return temperature.averageText+" "+heatText
    }
    var thermalDetail: String {
        (temperature.map { $0.summary+" · " } ?? "")+"热状态"+heatText
    }
    var heatText: String {
        switch heat { case .nominal: return "正常"; case .fair: return "温热"; case .serious: return "偏热"; case .critical: return "高温"; @unknown default: return "未知" }
    }
    var memFraction: Double? { used.map { min(max($0 / Metrics.total, 0), 1) } }
}
final class Metrics {
    static let giB = 1073741824.0
    static let total = Double(ProcessInfo.processInfo.physicalMemory) / giB
    static let cores = ProcessInfo.processInfo.processorCount
    // Retain the exact model for the menu and for matching sensor families.
    static func modelName(_ brand: String) -> String {
        var parts = brand.split(whereSeparator: { $0.isWhitespace })
        if parts.first == "Apple" { parts.removeFirst() }
        return parts.isEmpty ? "Mac" : parts.joined(separator: " ")
    }
    static func badge(_ model: String) -> String {
        guard let family = model.split(separator: " ").first,
              family.first == "M", family.count > 1, family.dropFirst().allSatisfy({$0.isNumber}) else {return model}
        return String(family)
    }
    static let chipBadge = badge(chip)
    static let chip: String = {
        var bytes=[CChar](repeating: 0, count: 160)
        var size=bytes.count
        guard sysctlbyname("machdep.cpu.brand_string", &bytes,&size,nil,0)==0 else {return "Mac"}
        return modelName(String(cString:bytes))
    }()
    private let port = mach_host_self()
    private var previous: Counters?
    private var lastTime = 0.0
    private(set) var history: [Reading] = []
    var latest: Reading { history.last ?? Reading() }
    deinit { mach_port_deallocate(mach_task_self_, port) }
    private func ticks() -> Counters? {
        var cpu = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue:cpu)/MemoryLayout<integer_t>.size)
        let n = Int(count)
        let rc = withUnsafeMutablePointer(to:&cpu) { p in
            p.withMemoryRebound(to:integer_t.self,capacity:n) {
                host_statistics(port, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard rc == KERN_SUCCESS else { return nil }
        let t=cpu.cpu_ticks
        return Counters(user:t.0,system:t.1,idle:t.2,nice:t.3)
    }
    func reset() {
        history.removeAll(keepingCapacity:true)
        previous=nil
        lastTime=0
    }
    @discardableResult func sample(temperature: CPUTemperature? = nil, traffic:Traffic=Traffic(), power:Energy=Energy()) -> Reading {
        let now = ProcessInfo.processInfo.systemUptime
        if now-lastTime>12 || (history.last.map { Date().timeIntervalSince($0.date)>12 } ?? false) { reset() }
        var r=Reading(temperature:temperature,traffic:traffic,power:power)
        let current=ticks()
        if let previous, let current { r.distribution=current.distribution(since:previous) }
        previous=current
        lastTime=now
        var mem=vm_statistics64_data_t()
        var count=mach_msg_type_number_t(MemoryLayout.size(ofValue:mem)/MemoryLayout<integer_t>.size)
        let n=Int(count)
        let result=withUnsafeMutablePointer(to:&mem) { p in
            p.withMemoryRebound(to:integer_t.self,capacity:n) {
                host_statistics64(port, HOST_VM_INFO64,$0,&count)
            }
        }
        if result==KERN_SUCCESS {
            // Approximate non-reclaimable physical use. Exclude file cache and purgeable pages.
            let page=UInt64(vm_kernel_page_size)
            r.memory=MemoryBreakdown(total:ProcessInfo.processInfo.physicalMemory,
                internalBytes:UInt64(mem.internal_page_count)*page,
                purgeable:UInt64(mem.purgeable_count)*page,
                wired:UInt64(mem.wire_count)*page,
                compressed:UInt64(mem.compressor_page_count)*page)
        }
        var x=xsw_usage()
        var size = MemoryLayout.size(ofValue:x)
        if sysctlbyname("vm.swapusage",&x,&size,nil,0)==0 { r.swap=Double(x.xsu_used)/Self.giB }
        var level:Int32=0
        size=MemoryLayout.size(ofValue:level)
        if sysctlbyname("kern.memorystatus_vm_pressure_level",&level,&size,nil,0)==0 {
            r.pressure=Pressure(rawValue:Int(level)) ?? .unknown
        }
        var load=0.0
        if getloadavg(&load,1)==1 {r.load=load}
        r.heat=ProcessInfo.processInfo.thermalState
        history.append(r)
        history.removeAll { r.date.timeIntervalSince($0.date)>60.1 || r.date < $0.date }
        if history.count>65 { history.removeFirst(history.count-65) }
        return r
    }
}
