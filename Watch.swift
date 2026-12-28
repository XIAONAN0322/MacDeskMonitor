import Foundation
import Darwin

struct CPUIncident: Sendable {
    struct Key:Hashable, Sendable {
        let pid:pid_t
        let start:UInt64
        let since:Double
    }
    let key:Key
    let name:String
    let values:[Double]
    let duration:Int
    var share:Double {values.last ?? 0}
}

struct WatchResult: Sendable {
    var incidents=[CPUIncident]()
    var readable=0
    var monitoring=false
    var ready=false
}

// This stays independent of the foreground ranking. No command lines, paths,
// icons or subprocesses. Resolve a short name only after a sustained hit.
struct CPUWatch {
    static let threshold=0.20
    static let duration=180.0
    private var previous=[pid_t:CPUSample]()
    private struct Run {
        let key:CPUIncident.Key
        var history=[Double]()
        var name:String?
    }
    private var runs=[pid_t:Run]()
    private var last:Double?
    private var cached=WatchResult()
    mutating func read(at now:Double,enabled:Bool) -> WatchResult {
        guard enabled else {
            if last != nil {self=Self()}
            return WatchResult()
        }
        if let last, now-last<9.8 {return cached}
        let count=proc_listallpids(nil,0)
        guard count>0 else {return accept([:],at:now)}
        var pids=[pid_t](repeating:0,count:Int(count)+128)
        let size=Int32(pids.count*MemoryLayout<pid_t>.stride)
        let length=proc_listallpids(&pids,size)
        guard length>0 else {return accept([:],at:now)}
        var samples=[pid_t:CPUSample](minimumCapacity:Int(length))
        for pid in pids.prefix(Int(length)) where pid>0 {
            var u=rusage_info_v2()
            let ok=withUnsafeMutablePointer(to:&u) { p in
                p.withMemoryRebound(to:rusage_info_t?.self,capacity:1){proc_pid_rusage(pid,RUSAGE_INFO_V2,$0)}
            }
            if ok==0 && u.ri_proc_start_abstime>0 {samples[pid]=CPUSample(u)}
        }
        return accept(samples,at:now)
    }
    mutating func accept(_ current:[pid_t:CPUSample],at now:Double)->WatchResult {
        defer {previous=current;last=now}
        cached=WatchResult(readable:current.count,monitoring:true)
        guard let last,now>last,now-last<=18,!previous.isEmpty,!current.isEmpty else {
            runs.removeAll()
            return cached
        }
        var active=[pid_t:Run]()
        for (pid,sample) in current {
            guard let prior=previous[pid],let fraction=sample.share(since:prior),
                  case let .mach(start)=sample.source else {continue}
            cached.ready=true
            guard fraction>Self.threshold else {continue}
            var run=runs[pid] ?? Run(key:.init(pid:pid,start:start,since:last))
            run.history.append(fraction)
            if run.history.count>30 {run.history.removeFirst()}
            let elapsed=now-run.key.since
            if elapsed>=Self.duration {
                if run.name==nil {
                    var name=[CChar](repeating:0,count:256)
                    if proc_name(pid,&name,UInt32(name.count))>0 {run.name=String(cString:name)}
                }
                cached.incidents.append(.init(key:run.key,name:run.name ?? "进程 \(pid)",
                                              values:run.history,duration:Int(elapsed)))
            }
            active[pid]=run
        }
        runs=active
        cached.incidents.sort{$0.share==$1.share ? $0.key.pid<$1.key.pid : $0.share>$1.share}
        return cached
    }
}

struct SignalSample:Sendable {
    var temperature:CPUTemperature?
    var traffic=Traffic()
    var power=Energy()
    var watch=WatchResult()
}

// Single worker driven by the existing card timer. No extra wakeup timer.
actor MonitorSampler {
    private let thermometer=CPUThermometer()
    private let power=PowerMeter()
    private var meter=NetworkMeter()
    private var watch=CPUWatch()
    func clearWatch() {watch=CPUWatch()}
    func sample(afterWake:Bool,active:Bool,enabled:Bool)->SignalSample {
        if afterWake {
            thermometer.reset()
            power.reset()
            meter=NetworkMeter()
            watch=CPUWatch()
        }
        let now=ProcessInfo.processInfo.systemUptime
        return SignalSample(temperature:thermometer.read(),traffic:meter.read(at:now),
                            power:power.read(at:now,active:active),watch:watch.read(at:now,enabled:enabled))
    }
}
