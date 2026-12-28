import AppKit
import Combine

struct MemoryItem: Identifiable {
    let id: ProcessKey
    let name: String
    let bytes: UInt64
    let app: AppMemory?

    let service:ServiceLabel?
    let members:[ProcessMemory]

    static func top(_ apps:[AppMemory],_ processes:[ProcessMemory],onlyApps:Bool) -> [Self] {
        var items=apps.compactMap { app in
            app.bytes.map{ Self(id:app.id,name:app.name,bytes:$0,app:app,service:nil,members:app.children) }
        }
        if !onlyApps {
            let linked=Set(apps.flatMap{$0.children.map(\.id)})
            var pages=[ProcessMemory]()
            func add(_ group:[ProcessMemory]) {
                guard let first=group.first else {return}
                let description=ServiceLabel.describe(first)
                // Keep a group's disclosure open as the memory ranking changes.
                let key=group.min(by:{$0.id.pid<$1.id.pid})?.id ?? first.id
                let total=group.reduce(UInt64(0)){$0+($1.bytes ?? 0)}
                items.append(Self(id:key,name:description.title,bytes:total,app:nil,
                                  service:description,members:group))
            }
            for p in processes where p.bytes != nil && !linked.contains(p.id) {
                if ServiceLabel.isWebContent(p) {pages.append(p)} else {add([p])}
            }
            add(pages)
        }
        return Array(items.sorted {
            if $0.bytes==$1.bytes {return $0.id.pid<$1.id.pid}
            return $0.bytes>$1.bytes
        }.prefix(15))
    }
}

@MainActor final class MemoryModel: ObservableObject {
    let mode: Ranking
    init(mode:Ranking = .memory) { self.mode=mode }
    var isCPU:Bool { mode == .cpu }
    var listedCPU:Double? {
        items.isEmpty ? nil : items.compactMap(\.cpu).reduce(0,+)
    }

    @Published private(set) var items=[MemoryItem]()
    @Published private(set) var overview=Reading()
    @Published var temperature: CPUTemperature?
    @Published private(set) var onlyApps=false
    @Published var expanded:ProcessKey?
    @Published var showAccounting=false
    // Sum unrounded parent rows only. Expanding details never counts children twice.
    var listedBytes:UInt64? {
        items.isEmpty ? nil : items.reduce(UInt64(0)) {$0+$1.bytes}
    }
    var listedTitle:String {
        if items.isEmpty {return "列表合计"}
        if onlyApps {return "应用合计（"+String(items.count)+" 项）"}
        return "前 "+String(items.count)+" 项合计"
    }
    private var apps=[AppMemory]()
    private var processes=[ProcessMemory]()
    @Published private(set) var selected=Set<ProcessKey>()
    @Published private(set) var confirmation=[AppMemory]()
    @Published private(set) var notice=""
    @Published private(set) var ready=false
    private var waiting=[AppMemory]()
    private var skipped=0
    private var requestedAt=Date.distantPast
    private var loop:Task<Void,Never>?

    func setOnlyApps(_ on:Bool) {
        guard confirmation.isEmpty else {return}
        if isCPU && onlyApps != on {
            expanded=nil
            selected=[]
        }
        onlyApps=on
        applyFilter()
    }
    private func applyFilter() {
        let result=isCPU ? MemoryItem.topCPU(apps,processes,onlyApps:onlyApps)
                         : MemoryItem.top(apps,processes,onlyApps:onlyApps)
        let eligible=Set(result.filter{$0.app?.canQuit==true}.map(\.id))
        if !selected.isSubset(of:eligible) {
            selected.formIntersection(eligible)
            notice="已取消勾选不在当前列表中的应用。"
        }
        if let expanded, !result.contains(where:{$0.id==expanded}) {self.expanded=nil}
        items=result
    }

    func start() {
        guard loop==nil else {return}
        let cpu=isCPU
        loop=Task { [weak self] in
            let system=Metrics()
            var previous:[ProcessMemory]?
            var lastReading:Date?
            while !Task.isCancelled {
                guard self != nil else { return }
                if self?.confirmation.isEmpty == true && (!cpu || self?.selected.isEmpty == true) {
                    let baseline=previous
                    let data=await Task.detached(priority:.userInitiated) {
                        let current=ProcessMemory.readAll(cpu:cpu)
                        if let baseline {return CPUSample.measure(current,since:baseline)}
                        return current
                    }.value
                    guard !Task.isCancelled else {return}
                    let reading=system.sample()
                    if cpu {
                        previous=data
                        let gap=lastReading.map {reading.date.timeIntervalSince($0)} ?? 0
                        lastReading=reading.date
                        if baseline==nil || gap>12 || gap<0 {
                            // One real interval before the first ranking or after a long sleep.
                            try? await Task.sleep(for:.milliseconds(850))
                            continue
                        }
                    }
                    self?.update(data,overview:reading)
                } else if previous != nil {
                    // Don't poll every process while the user is reviewing a frozen list.
                    previous=nil
                    lastReading=nil
                    system.reset()
                }
                try? await Task.sleep(for:.seconds(cpu ? 2:3))
            }
        }
    }
    func stop() {
        loop?.cancel()
        loop=nil
        confirmation=[]
        selected=[]
        expanded=nil
        waiting=[]
        notice=""
        onlyApps=false
        showAccounting=false
        items=[]
        processes=[]
        apps=[]
        ready=false
    }

    func update(_ data:[ProcessMemory],overview:Reading) {
        // CPU ranks move quickly. Keep the displayed snapshot stable during
        // selection and recheck the process identity again at confirmation.
        guard confirmation.isEmpty, !isCPU || selected.isEmpty else {return}
        self.overview=overview
        let current=AppMemory.grouped(data,applications:NSWorkspace.shared.runningApplications)
        if !waiting.isEmpty {
            let remaining=waiting.filter{$0.isSameRunningApp()}
            if remaining.isEmpty || Date().timeIntervalSince(requestedAt)>12 {
                let count=waiting.count-remaining.count
                var message=remaining.isEmpty ? "已退出 \(count) 个应用。" : "仍有 \(remaining.count) 个应用在运行，请检查保存提示。"
                if skipped>0 {message+="已跳过 \(skipped) 项。"}
                waiting=[]
                notice=message
            }
        }
        apps=current
        processes=data
        applyFilter()
        ready=true
    }
    func choose(_ app:AppMemory) {
        guard confirmation.isEmpty, !busy, app.canQuit, items.contains(where:{$0.id==app.id && $0.app?.canQuit==true}) else {return}
        if !selected.insert(app.id).inserted {selected.remove(app.id)}
        if waiting.isEmpty {notice=""}
    }
    func clearSelection() {selected=[]}
    func prepareQuit() {
        guard confirmation.isEmpty,!selected.isEmpty,waiting.isEmpty else {return}
        let candidates=apps.filter{selected.contains($0.id) && $0.canQuit}
        guard !candidates.isEmpty, candidates.count==selected.count, candidates.allSatisfy({$0.isSameRunningApp()}) else {
            selected=[]
            notice="应用状态有变化，请重新选择。"
            return
        }
        confirmation=candidates
    }
    func cancelQuit() {confirmation=[]}
    var busy:Bool {!waiting.isEmpty}
    func confirmQuit() {
        guard !confirmation.isEmpty,waiting.isEmpty else {return}
        let targets=confirmation
        confirmation=[]
        selected=[]
        requestedAt=Date()
        waiting=targets.filter{$0.requestQuit()}
        skipped=targets.count-waiting.count
        notice=waiting.isEmpty ? "应用已变化或拒绝退出，请重新查看。" : "已请求退出 \(waiting.count) 个应用，请留意保存提示。"
    }
}
