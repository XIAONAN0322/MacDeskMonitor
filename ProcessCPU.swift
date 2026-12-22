import Foundation
import Darwin

enum Ranking { case cpu, memory }

// ri_user_time, ri_system_time and mach_absolute_time share Mach time units.
// Only compare the same process across the two samples. Never use lifetime %CPU.
struct CPUSample: Sendable {
    enum Source:Equatable {
        case mach(UInt64)
        case system(String)
    }
    let source:Source
    let ticks: UInt64
    let instant: UInt64

    init(_ usage:rusage_info_v2, instant:UInt64=mach_absolute_time()) {
        source = .mach(usage.ri_proc_start_abstime)
        ticks=usage.ri_user_time + usage.ri_system_time
        self.instant=instant
    }
    init(start:String,centiseconds:UInt64,instant:UInt64) {
        source = .system(start)
        ticks=centiseconds
        self.instant=instant
    }
    func share(since last:Self) -> Double? {
        guard source==last.source, instant>last.instant, ticks>=last.ticks else {return nil}
        var elapsed=Double(instant-last.instant)
        switch source {
        case .mach(let birth):
            guard birth>0 else {return nil}
        case .system:
            var base=mach_timebase_info_data_t()
            guard mach_timebase_info(&base)==KERN_SUCCESS else {return nil}
            elapsed *= Double(base.numer)/Double(base.denom)/10_000_000
        }
        let capacity=elapsed*Double(Metrics.cores)
        return min(1,Double(ticks-last.ticks)/capacity)
    }

    static func measure(_ rows:[ProcessMemory],since previous:[ProcessMemory]) -> [ProcessMemory] {
        let baseline=Dictionary(uniqueKeysWithValues:previous.compactMap{ row in row.sample.map{ (row.id,$0) } })
        return rows.map { row in
            var current=row
            current.cpu=baseline[row.id].flatMap { row.sample?.share(since:$0) }
            return current
        }
    }
}

// For other users' services, libproc often returns only a name. Read the
// system's cumulative CPU clock at 10 ms resolution without command lines.
// These samples are display-only and cannot grant permission to quit anything.
enum SystemCPU {
    static func centiseconds(_ time:Substring) -> UInt64? {
        let fields=time.split(separator:":",omittingEmptySubsequences:false)
        guard fields.count==2,let minutes=UInt64(fields[0]),minutes<1_000_000_000 else {return nil}
        let parts=fields[1].split(separator:".",omittingEmptySubsequences:false)
        guard parts.count==2,let seconds=UInt64(parts[0]),seconds<60,
              parts[1].count==2,let fraction=UInt64(parts[1]),fraction<100 else {return nil}
        return (minutes*60+seconds)*100+fraction
    }

    static func supplement(_ rows:inout [ProcessMemory]) {
        guard rows.contains(where:{$0.sample==nil}) else {return}
        let task=Process()
        let pipe=Pipe()
        task.executableURL=URL(fileURLWithPath:"/bin/ps")
        task.arguments=["-A","-o","pid=,time=,lstart="]
        task.environment=["LC_ALL":"C"]
        task.standardOutput=pipe
        task.standardError=FileHandle.nullDevice
        task.standardInput=FileHandle.nullDevice
        let start=mach_absolute_time()
        do {try task.run()} catch {return}
        let data=pipe.fileHandleForReading.readDataToEndOfFile()
        let instant=start+(mach_absolute_time()-start)/2
        task.waitUntilExit()
        guard task.terminationStatus==0 else {return}
        let missing=Dictionary(uniqueKeysWithValues:rows.indices.compactMap{ i in
            rows[i].sample==nil ? (rows[i].id.pid,i) : nil
        })
        for line in String(decoding:data,as:UTF8.self).split(separator:"\n") {
            let fields=line.split(maxSplits:2,whereSeparator:\.isWhitespace)
            guard fields.count==3,let pid=pid_t(fields[0]),let i=missing[pid],
                  let count=centiseconds(fields[1]),!fields[2].isEmpty else {continue}
            rows[i].sample=CPUSample(start:String(fields[2]),centiseconds:count,instant:instant)
        }
    }
}

func cpuShare(_ fraction:Double?) -> String {
    guard let fraction else {return "—"}
    let value=fraction*100
    if value == 0 {return "0%"}
    if value < 0.01 {return "<0.01%"}
    return String(format:value<1 ? "%.2f%%":"%.1f%%",value)
}

extension MemoryItem {
    var cpu:Double? {
        let values=members.compactMap(\.cpu)
        return values.isEmpty ? nil:values.reduce(0,+)
    }

    static func topCPU(_ apps:[AppMemory],_ rows:[ProcessMemory],onlyApps:Bool) -> [Self] {
        func descending(_ lhs:ProcessMemory,_ rhs:ProcessMemory) -> Bool {
            if lhs.cpu==rhs.cpu {return lhs.id.pid<rhs.id.pid}
            return (lhs.cpu ?? -1) > (rhs.cpu ?? -1)
        }
        if onlyApps {
            let totals=apps.compactMap { app -> Self? in
                let children=app.children.sorted(by:descending)
                guard children.first?.cpu != nil else {return nil}
                return Self(id:app.id,name:app.name,bytes:app.bytes ?? 0,app:app,
                            service:nil,members:children)
            }
            return Array(totals.sorted { a,b in
                if a.cpu==b.cpu {return a.id.pid<b.id.pid}
                return (a.cpu ?? 0) > (b.cpu ?? 0)
            }.prefix(15))
        }

        // One row per PID in this mode. Only a GUI app's main PID can represent
        // a quit target. Helpers get a descriptive label, never a terminate action.
        let owners=Dictionary(uniqueKeysWithValues:apps.flatMap { app in
            app.children.map{ ($0.id,app) }
        })
        return rows.filter{$0.cpu != nil}.sorted(by:descending).prefix(15).map { row in
            let owner=owners[row.id]
            let app=owner?.id==row.id ? owner:nil
            var description:ServiceLabel?
            if let owner,app==nil {
                let role:String
                if row.name.hasSuffix("(Renderer)") {role="界面渲染"}
                else if row.name.hasSuffix("(GPU)") {role="图形处理"}
                else {role="辅助进程"}
                description=ServiceLabel(owner.name,role,"square.stack.3d.up",
                    "这是「\(owner.name)」的辅助进程。打开「只看应用」可查看合计用量，并选择退出整个应用。")
            } else if app==nil {
                description=ServiceLabel.describe(row)
            }
            return Self(id:row.id,name:app?.name ?? description?.title ?? row.name,
                        bytes:row.bytes ?? 0,app:app,service:description,members:[row])
        }
    }
}
