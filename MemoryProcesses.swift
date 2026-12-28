import AppKit
import Darwin

// A PID alone can be recycled while the confirmation view is open.
struct ProcessKey: Hashable, Sendable {
    let pid: pid_t
    let seconds: UInt64
    let micros: UInt64
}

struct ProcessMemory: Identifiable, Sendable {
    let id: ProcessKey
    let uid: uid_t?
    let name: String
    let executable: String
    let bytes: UInt64?

    var sample: CPUSample?
    var cpu: Double?

    static func identity(_ pid:pid_t) -> (ProcessKey,uid_t)? {
        var b=proc_bsdinfo()
        let size=Int32(MemoryLayout<proc_bsdinfo>.size)
        guard pid>0, proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&b,size)==size,
              b.pbi_pid==UInt32(pid), b.pbi_start_tvsec>0 else {return nil}
        return (ProcessKey(pid:pid,seconds:b.pbi_start_tvsec,micros:b.pbi_start_tvusec),b.pbi_uid)
    }
    static func readAll(cpu:Bool=false) -> [Self] {
        let estimate=proc_listallpids(nil,0)
        guard estimate>0 else {return []}
        var ids=[pid_t](repeating:0,count:Int(estimate)+256)
        let size=Int32(ids.count*MemoryLayout<pid_t>.stride)
        let count=proc_listallpids(&ids,size)
        guard count>0 else {return []}
        var buf=[CChar](repeating:0,count:4096)
        var result=[Self]()
        result.reserveCapacity(Int(count))
        var seen=Set<pid_t>()
        for pid in ids.prefix(Int(count)) where pid>0 && seen.insert(pid).inserted {
            let owner=identity(pid)
            var usage=rusage_info_v2()
            let ok=withUnsafeMutablePointer(to:&usage) { ptr in
                ptr.withMemoryRebound(to:rusage_info_t?.self,capacity:1) {
                    proc_pid_rusage(pid,RUSAGE_INFO_V2,$0)
                }
            } == 0
            let stamp = cpu && ok ? CPUSample(usage) : nil
            let path=proc_pidpath(pid,&buf,4096)>0 ? String(cString:buf) : ""
            var name=path.split(separator:"/").last.map(String.init) ?? ""
            if name.isEmpty && proc_name(pid,&buf,4096)>0 { name=String(cString:buf) }
            if name.isEmpty && !ok {continue}
            let id=owner?.0 ?? ProcessKey(pid:pid,seconds:0,micros:0)
            result.append(Self(id:id,uid:owner?.1,name:name.isEmpty ? "进程 \(pid)" : name,
                               executable:path,bytes:ok ? usage.ri_phys_footprint : nil,sample:stamp))
        }
        if cpu {
            SystemCPU.supplement(&result)
            // CPU ranks are sorted by CPU deltas later; a memory sort here is wasted.
            return result
        }
        return result.sorted {
            if ($0.bytes == nil) != ($1.bytes == nil) {return $0.bytes != nil}
            if $0.bytes != $1.bytes {return ($0.bytes ?? 0)>($1.bytes ?? 0)}
            return $0.id.pid < $1.id.pid
        }
    }
}

func memorySize(_ bytes:UInt64?) -> String {
    guard let bytes else {return "—"}
    let mb=Double(bytes)/1048576
    if mb>=1024 {return String(format:"%.2f GB",mb/1024)}
    if mb>0 && mb<1 {return "<1 MB"}
    return String(format:"%.0f MB",mb)
}

struct AppMemory: Identifiable {
    let id: ProcessKey
    let name: String
    let application: NSRunningApplication
    let bundle: URL?
    let icon: NSImage?
    let children: [ProcessMemory]
    let bytes: UInt64?
    let canQuit: Bool

    @MainActor static func eligible(_ app:NSRunningApplication, _ uid:uid_t?) -> Bool {
        guard uid==getuid(), app.processIdentifier>1, app.processIdentifier != getpid(),
              !app.isTerminated, app.activationPolicy == .regular,
              let identifier=app.bundleIdentifier, let url=app.bundleURL,
              url.pathExtension=="app", !url.path.hasPrefix("/System/Library/") else {return false}
        return !["com.apple.finder","com.apple.dock","com.apple.loginwindow",
                 "com.apple.systemuiserver","local.macwinstation.nodemac"].contains(identifier.lowercased())
    }

    @MainActor func isSameRunningApp() -> Bool {
        guard canQuit, let (current,uid)=ProcessMemory.identity(id.pid), current==id,
              let app=NSRunningApplication(processIdentifier:id.pid), app==application,
              app.bundleURL==bundle, Self.eligible(app,uid) else {return false}
        return true
    }

    @MainActor func requestQuit() -> Bool {
        guard isSameRunningApp() else {return false}
        return application.terminate()
    }

    // Count a helper only if its executable is inside a single matching app bundle.
    // A shared service, shell or unrelated child stays visible in the process list.
    @MainActor static func grouped(_ rows:[ProcessMemory],
                                  applications:[NSRunningApplication]) -> [Self] {
        let byPID=Dictionary(uniqueKeysWithValues:rows.map{($0.id.pid,$0)})
        var roots=[pid_t:NSRunningApplication]()
        var paths=[String:[pid_t]]()
        for app in applications where app.activationPolicy == .regular && !app.isTerminated {
            let pid=app.processIdentifier
            guard let main=byPID[pid], main.uid==getuid() else {continue}
            roots[pid]=app
            if let root=app.bundleURL?.path {paths[root,default:[]].append(pid)}
        }
        var groups=[pid_t:[ProcessMemory]]()
        for row in rows where row.uid==getuid() {
            if roots[row.id.pid] != nil {
                groups[row.id.pid,default:[]].append(row)
            } else if row.executable.contains(".app/") {
                var rest=row.executable[...]
                while let end=rest.range(of:".app/",options:.backwards) {
                    let root=String(rest[..<end.upperBound].dropLast())
                    if let owners=paths[root] {
                        if owners.count==1 {groups[owners[0],default:[]].append(row)}
                        break
                    }
                    rest=rest[..<end.lowerBound]
                }
            }
        }
        return roots.compactMap { pid,app -> Self? in
            guard let main=byPID[pid], let members=groups[pid] else {return nil}
            let sizes=members.compactMap(\.bytes)
            return Self(id:main.id,name:app.localizedName ?? main.name,application:app,bundle:app.bundleURL,
                        icon:app.icon,children:members,bytes:sizes.isEmpty ? nil : sizes.reduce(0,+),
                        canQuit:main.id.seconds>0 && eligible(app,main.uid))
        }.sorted{
            if $0.bytes != $1.bytes {return ($0.bytes ?? 0)>($1.bytes ?? 0)}
            return $0.id.pid < $1.id.pid
        }
    }
}
