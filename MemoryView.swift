import SwiftUI

struct MemoryView: View {
    @ObservedObject var model:MemoryModel
    var skin:CardSkin = .classic
    let close:()->Void
    @Environment(\.colorScheme) var scheme
    private var palette:CardSkin.Palette { skin.palette(dark:scheme == .dark) }
    private var tint:Color { Color(nsColor:model.isCPU ? palette.cpu:palette.memory) }
    private var buttonTint:Color {
        let light=skin.palette(dark:false)
        return Color(nsColor:model.isCPU ? light.cpu:light.memory)
    }
    private var pressure:Color {
        switch model.overview.pressure {
        case .normal:return scheme == .dark ? Color(red:0.33,green:0.89,blue:0.73):Color(red:0,green:0.44,blue:0.32)
        case .warning:return .orange
        case .critical:return .red
        case .unknown:return .secondary
        }
    }
    var body: some View {
        VStack(spacing:0) {
            if model.isCPU {cpuHeader} else {header}
            Divider()
            ranking
            Divider()
            footer
        }
        .disabled(!model.confirmation.isEmpty)
        .accessibilityHidden(!model.confirmation.isEmpty)
        .overlay {
            if !model.confirmation.isEmpty {
                ZStack {
                    Color.black.opacity(0.48).contentShape(Rectangle()).onTapGesture {model.cancelQuit()}
                    review.padding(.horizontal,15)
                }
            }
        }
        .tint(tint)
        .background(LinearGradient(colors:[Color(nsColor:palette.top),Color(nsColor:palette.bottom)],
            startPoint:.topLeading,endPoint:.bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius:19,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:19,style:.continuous).strokeBorder(Color.primary.opacity(0.13)))
    }
    private var dismissButton:some View {
        Button(action:close) {
            Image(systemName:"xmark").font(.system(size:11,weight:.bold))
                .frame(width:24,height:24).background(.primary.opacity(0.09),in:Circle())
        }.buttonStyle(.plain).help("关闭面板（Esc）").accessibilityLabel("关闭")
    }
    private struct Segment:Identifiable {
        let id:String
        let bytes:UInt64?
        let color:Color
        let hint:String
    }
    private func composition(_ memory:MemoryBreakdown?) -> some View {
        let dark=scheme == .dark
        let parts=[
            Segment(id:"应用与后台",bytes:memory?.app,color:tint,
                    hint:"应用和后台进程使用的未压缩内存估算值，已扣除可清理部分。"),
            Segment(id:"系统锁定",bytes:memory?.wired,color:Color(nsColor:NSColor(rgb:[.dials,.terminal,.turbine,.peak,.racing].contains(skin) ? (dark ? 0xbda4ff:0x773bcc):(dark ? 0xf5ba6f:0xab5b10))),
                    hint:"系统和驱动需要留在物理内存中的部分，也叫联动内存。"),
            Segment(id:"已压缩",bytes:memory?.compressed,color:Color(nsColor:NSColor(rgb:dark ? 0x6bbdff:0x2375c1)),
                    hint:"压缩数据实际占用的物理内存，已经算进整机已用量。"),
            Segment(id:"剩余",bytes:memory?.remaining,color:Color(nsColor:NSColor(rgb:skin == .needle ? (dark ? 0xc6a8ff:0x7644b1):(dark ? 0x57d8bb:0x008164))),
                    hint:"总内存减去整机已用量，包含可回收的文件缓存。")
        ]
        return VStack(spacing:10) {
            GeometryReader { proxy in
                HStack(spacing:0) {
                    if let memory,memory.total>0 {
                        ForEach(parts) { part in
                            let ratio=Double(part.bytes ?? 0)/Double(memory.total)
                            Rectangle().fill(part.color).frame(width:proxy.size.width*ratio)
                        }
                    } else {
                        Rectangle().fill(.primary.opacity(0.08))
                    }
                }.clipShape(Capsule())
            }.frame(height:9).accessibilityHidden(true)
            HStack(alignment:.top,spacing:0) {
                ForEach(parts) { part in
                    VStack(alignment:.leading,spacing:3) {
                        HStack(spacing:4) {
                            Circle().fill(part.color).frame(width:7,height:7)
                            Text(part.id).font(.system(size:11.5,weight:.medium)).foregroundStyle(.secondary)
                        }
                        Text(memorySize(part.bytes)).font(.system(size:13,weight:.semibold,design:.rounded))
                        Text(physicalShare(part.bytes)).font(.system(size:11,weight:.medium,design:.rounded))
                            .foregroundStyle(part.color)
                    }.lineLimit(1).monospacedDigit()
                     .frame(maxWidth:.infinity,alignment:.center)
                     .accessibilityElement(children:.combine)
                     .help(part.hint)
                }
            }
        }
    }
    private var header:some View {
        let r=model.overview
        return VStack(alignment:.leading,spacing:9) {
            HStack(spacing:8) {
                Image(systemName:"memorychip").foregroundStyle(tint).font(.system(size:17,weight:.medium))
                Text("整机内存").font(.system(size:16,weight:.semibold))
                Spacer()
                Text("交换 "+gb(r.swap)).font(.system(size:11,weight:.medium)).foregroundStyle(.secondary)
                    .help("当前使用的磁盘交换空间，单独显示。")
                HStack(spacing:5) {
                    Circle().fill(pressure).frame(width:6,height:6)
                    Text("压力"+r.pressure.text).font(.system(size:11,weight:.semibold))
                }.foregroundStyle(pressure).padding(.horizontal,9).padding(.vertical,4).background(pressure.opacity(0.11),in:Capsule())
                dismissButton
            }
            HStack(alignment:.firstTextBaseline,spacing:5) {
                Text(gb(r.used)).font(.system(size:24,weight:.bold,design:.rounded))
                Text("/ "+String(Int(Metrics.total.rounded()))+" GB").font(.system(size:13,weight:.medium)).foregroundStyle(.secondary)
                Spacer()
                Text(physicalShare(r.memory?.used))
                    .font(.system(size:19,weight:.bold,design:.rounded)).foregroundStyle(tint)
            }.monospacedDigit().help("整机已用量包含应用与后台、系统锁定和已压缩三部分。")
            composition(r.memory)
        }.padding(.horizontal,18).padding(.top,13).padding(.bottom,12)
    }
    private var cpuHeader:some View {
        let r=model.overview
        let heat:Color
        switch r.heat {
        case .nominal:heat=tint
        case .fair,.serious:heat = .orange
        case .critical:heat = .red
        @unknown default:heat = .secondary
        }
        let parts:[(String,Double?,Color)]=[
            ("用户",r.distribution?.user,tint),
            ("系统",r.distribution?.system,Color(nsColor:NSColor(rgb:[.sunset,.blade,.needle].contains(skin) ? (scheme == .dark ? 0x88daff:0x096fa8):(scheme == .dark ? 0xf5ba6f:0xa7540c)))),
            ("空闲",r.distribution?.idle,Color.secondary)
        ]
        return VStack(alignment:.leading,spacing:10) {
            HStack(spacing:8) {
                Image(systemName:"cpu").foregroundStyle(tint).font(.system(size:17,weight:.medium))
                Text("整机 CPU").font(.system(size:16,weight:.semibold))
                Spacer()
                Text(Metrics.chip+" · \(Metrics.cores) 核").font(.system(size:12,weight:.medium)).foregroundStyle(.secondary)
                    .help("1 个核心满载约占 "+cpuShare(1/Double(Metrics.cores)))
                HStack(spacing:5) {
                    Circle().fill(heat).frame(width:6,height:6)
                    Text("热状态"+r.heatText).font(.system(size:11,weight:.semibold))
                }.foregroundStyle(heat).padding(.horizontal,9).padding(.vertical,4).background(heat.opacity(0.11),in:Capsule())
                dismissButton
            }
            HStack(alignment:.firstTextBaseline,spacing:6) {
                Text(cpuShare(r.cpu)).font(.system(size:25,weight:.bold,design:.rounded))
                Text("使用中").font(.system(size:12,weight:.medium)).foregroundStyle(.secondary)
                Spacer()
                if let t=model.temperature {
                    HStack(spacing:5) {
                        Image(systemName:"thermometer.medium").foregroundStyle(heat)
                        Text("平均").foregroundStyle(.secondary)
                        Text(t.averageText).fontWeight(.semibold).foregroundStyle(Color(nsColor:t.averageBand.ink(dark:scheme == .dark)))
                        Text("最热").foregroundStyle(.secondary).padding(.leading,5)
                        Text(t.hottestText).fontWeight(.semibold).foregroundStyle(Color(nsColor:t.hottestBand.ink(dark:scheme == .dark)))
                    }.font(.system(size:12)).lineLimit(1).help(t.hint)
                     .accessibilityElement(children:.combine)
                } else {
                    Text("1 个核心满载约占 "+cpuShare(1/Double(Metrics.cores)))
                        .font(.system(size:11.5)).foregroundStyle(.secondary)
                }
            }.monospacedDigit()
            GeometryReader { proxy in
                HStack(spacing:0) {
                    ForEach(0..<3,id:\.self) { i in
                        Rectangle().fill(parts[i].2.opacity(i==2 ? 0.28:1))
                            .frame(width:proxy.size.width*(parts[i].1 ?? 0))
                    }
                }.clipShape(Capsule())
            }.frame(height:9).accessibilityHidden(true)
            HStack(spacing:0) {
                ForEach(0..<3,id:\.self) { i in
                    HStack(spacing:5) {
                        Circle().fill(parts[i].2).frame(width:7,height:7)
                        Text(parts[i].0).font(.system(size:11.5,weight:.medium)).foregroundStyle(.secondary)
                        Text(cpuShare(parts[i].1)).font(.system(size:12.5,weight:.semibold,design:.rounded))
                    }.lineLimit(1).monospacedDigit().frame(maxWidth:.infinity,alignment:.center)
                     .accessibilityElement(children:.combine)
                }
            }.help("用户和系统相加是整机 CPU 使用率，其余为空闲。")
        }.padding(.horizontal,18).padding(.top,13).padding(.bottom,12)
    }
    private var rankTitle:String {
        if model.isCPU {return model.onlyApps ? "CPU 前 15 个应用":"CPU 前 15 个进程"}
        return "内存占用前 15 项"
    }
    private var ranking:some View {
        VStack(spacing:0) {
            HStack {
                Text(rankTitle).font(.system(size:12,weight:.semibold))
                    .help(model.isCPU ? "按最近一次采样间隔内的 CPU 使用率排序。「只看应用」会合并可归属的辅助进程。":"按可读取的内存占用排序。应用包含可识别的辅助进程，独立服务单列。")
                Image(systemName:"arrow.down").font(.system(size:10,weight:.semibold))
                Text(model.isCPU ? "·  占整机比例":"·  占总内存比例").font(.system(size:11)).foregroundStyle(.secondary)
                Spacer()
                Toggle("只看应用",isOn:Binding(get:{model.onlyApps},set:model.setOnlyApps))
                    .toggleStyle(.switch).controlSize(.mini).font(.system(size:12))
            }.padding(.horizontal,18).frame(height:36)
            if model.items.isEmpty {
                if model.ready {
                    Text(model.isCPU ? "暂无可读取的 CPU 数据":"暂无可读取的内存数据").foregroundStyle(.secondary).frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    VStack(spacing:9) {
                        ProgressView().controlSize(.small)
                        if model.isCPU {Text("正在采样 CPU…").font(.system(size:12)).foregroundStyle(.secondary)}
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            } else {
                ScrollView {
                    VStack(spacing:2) {
                        ForEach(model.items) { item in
                            entry(item)
                        }
                    }.padding(.horizontal,9).padding(.bottom,6)
                }.id(model.onlyApps)
            }
        }
    }
    @ViewBuilder private func icon(_ app:AppMemory?,symbol:String="gearshape.2") -> some View {
        if let image=app?.icon {
            Image(nsImage:image).resizable().scaledToFit().frame(width:29,height:29)
        } else {
            Image(systemName:symbol).font(.system(size:14,weight:.medium)).foregroundStyle(tint)
                .frame(width:26,height:26).background(tint.opacity(0.10),in:RoundedRectangle(cornerRadius:7))
                .frame(width:29,height:29)
        }
    }
    private func entry(_ item:MemoryItem) -> some View {
        let picked=model.selected.contains(item.id)
        let open=model.expanded==item.id
        let app=item.app
        let multiple=item.members.count>1
        let count=String(item.members.count)+" 个进程"
        let single=model.isCPU && !model.onlyApps
        let kind=item.service?.subtitle ?? (single ? "主进程":count)
        let subtitle=single ? kind+" · PID "+String(item.id.pid):kind
        let title=item.name+((app == nil && multiple) ? " · "+count:"")
        let raw=(item.members.first?.name ?? item.name)
        return VStack(spacing:0) {
            HStack(spacing:8) {
                if let app,app.canQuit {
                    Button {model.choose(app)} label:{
                        Image(systemName:picked ? "checkmark.circle.fill":"circle")
                            .foregroundStyle(picked ? tint:Color.secondary)
                            .font(.system(size:17,weight:.medium)).frame(width:23,height:34).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(model.busy).accessibilityLabel((picked ? "取消选择":"选择")+app.name)
                    .help(picked ? "取消选择":"选择要退出的应用")
                } else {
                    Image(systemName:"lock").font(.system(size:12,weight:.medium)).foregroundStyle(.tertiary)
                        .frame(width:23,height:34).help("只读，不能从这里退出")
                }
                Button {model.expanded=open ? nil:item.id} label:{
                    HStack(spacing:8) {
                        icon(app,symbol:item.service?.symbol ?? "gearshape.2")
                        VStack(alignment:.leading,spacing:3) {
                            Text(title).lineLimit(1).truncationMode(.middle).font(.system(size:13,weight:.semibold))
                            HStack(spacing:4) {
                                Text(subtitle).lineLimit(1).font(.system(size:11))
                                Image(systemName:open ? "chevron.up":"chevron.down").font(.system(size:8,weight:.bold))
                            }.foregroundStyle(.secondary)
                        }
                        Spacer(minLength:0)
                        if model.isCPU {cpuAmount(item.cpu)} else {amounts(item.bytes)}
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help((app == nil ? raw+" · 点击查看用途":"点击查看 "+item.name+" 的进程"))
            }.padding(.horizontal,9).frame(height:45)
            if open {detail(item)}
        }.background(RoundedRectangle(cornerRadius:10).fill(tint.opacity(picked ? 0.13 : open ? 0.075:0)))
    }
    private func cpuAmount(_ share:Double?,small:Bool=false) -> some View {
        Text(cpuShare(share)).font(.system(size:small ? 11:13,weight:.semibold,design:.rounded))
            .monospacedDigit().foregroundStyle(tint)
            .frame(width:63,height:small ? 16:23)
            .background(tint.opacity(small ? 0:0.105),in:RoundedRectangle(cornerRadius:7))
            .help("占整机全部核心的比例，整机满载为 100%。")
    }
    private func amounts(_ bytes:UInt64?,small:Bool=false) -> some View {
        HStack(spacing:8) {
            Text(memorySize(bytes)).font(.system(size:small ? 11:12.5,weight:.semibold,design:.rounded))
                .frame(width:small ? 64:67,alignment:.trailing)
            Text(physicalShare(bytes)).font(.system(size:small ? 10.5:11.5,weight:.semibold,design:.rounded))
                .foregroundStyle(tint).frame(width:50,height:20)
                .background(tint.opacity(small ? 0:0.105),in:RoundedRectangle(cornerRadius:6))
        }.fixedSize().monospacedDigit()
        .help("占本机 "+String(Int(Metrics.total.rounded()))+" GB 物理内存的比例")
    }
    private func detail(_ item:MemoryItem) -> some View {
        VStack(alignment:.leading,spacing:6) {
            if let service=item.service {
                Text(service.explanation).font(.system(size:12)).lineSpacing(2)
                    .fixedSize(horizontal:false,vertical:true).padding(.bottom,3)
                if let original=item.members.first?.name {
                    Text(original).foregroundStyle(.secondary).font(.system(size:10.5,design:.monospaced))
                        .fixedSize(horizontal:false,vertical:true)
                }
            }
            ForEach(item.members.prefix(15)) { child in
                HStack(spacing:5) {
                    if item.app != nil {
                        Text(child.name).lineLimit(1).truncationMode(.middle).help(child.name)
                    }
                    Text("PID "+String(child.id.pid)).foregroundStyle(.secondary).fixedSize()
                    Spacer(minLength:0)
                    if model.isCPU {cpuAmount(child.cpu,small:true)} else {amounts(child.bytes,small:true)}
                }
            }
            if item.members.count>15 {Text("仅展开占用最高的 15 个进程").foregroundStyle(.secondary)}
        }.font(.system(size:11)).monospacedDigit().padding(.leading,18).padding(.trailing,9).padding(.bottom,10)
    }
    private var accountingText:String {
        if model.isCPU {
            return "整机包含所有任务。下方只合计上榜的可读取进程，按应用查看时包含可归属的辅助进程。刚启动的进程需要两次采样才能计入。"
        }
        return "上方统计整台 Mac，压缩数据按实际占用计算。这里仅合计列表中的进程，压缩数据按原大小计算。两者均以整机总内存为分母。"
    }
    private var footer:some View {
        VStack(alignment:.leading,spacing:7) {
            HStack(spacing:5) {
                Button {model.showAccounting.toggle()} label:{
                    HStack(spacing:6) {
                        Text(model.listedTitle).font(.system(size:12.5,weight:.semibold))
                        Image(systemName:model.showAccounting ? "info.circle.fill":"info.circle")
                            .font(.system(size:12)).foregroundStyle(model.showAccounting ? tint:Color.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help("为何合计与整机用量不同？")
                Spacer()
                if model.isCPU {cpuAmount(model.listedCPU)} else {amounts(model.listedBytes)}
            }
            .contentShape(Rectangle())
            .help(accountingText)
            if model.showAccounting {
                Text(accountingText)
                    .font(.system(size:11.5)).foregroundStyle(.secondary)
                    .lineSpacing(2).fixedSize(horizontal:false,vertical:true)
            }
            if !model.notice.isEmpty {
                Text(model.notice).font(.system(size:11)).foregroundStyle(tint).fixedSize(horizontal:false,vertical:true)
            }
            HStack(spacing:8) {
                if model.selected.isEmpty {
                    Text(model.isCPU ? (model.onlyApps ? "含辅助进程，勾选后可退出整个应用":"辅助进程只读，退出应用可选「只看应用」"):"仅合计上榜进程，压缩前计量").font(.system(size:11)).foregroundStyle(.secondary)
                } else {
                    Text("已选 \(model.selected.count) 个应用"+(model.isCPU ? " · 已暂停刷新":"")).font(.system(size:12,weight:.medium))
                    Button("清空",action:model.clearSelection).buttonStyle(.plain).foregroundStyle(tint)
                }
                Spacer()
                Button("退出所选…",action:model.prepareQuit).buttonStyle(.borderedProminent).controlSize(.large)
                    .tint(buttonTint)
                    .disabled(model.selected.isEmpty || model.busy)
            }
        }.padding(.horizontal,18).padding(.vertical,10)
    }
    private var review:some View {
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Image(systemName:"rectangle.portrait.and.arrow.right").foregroundStyle(tint).font(.title2)
                Text("退出这 \(model.confirmation.count) 个应用？").font(.system(size:17,weight:.semibold))
                Spacer()
            }
            Text("请先保存正在编辑的内容。应用可能会弹出保存提示，也可以取消退出。")
                .font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Divider()
            ScrollView {
                VStack(spacing:10) {
                    ForEach(model.confirmation) { app in
                        HStack(spacing:10) {
                            icon(app)
                            Text(app.name).fontWeight(.semibold).lineLimit(2)
                            Spacer()
                            Text("PID "+String(app.id.pid)).foregroundStyle(.secondary).font(.system(size:11))
                        }.padding(.trailing,6)
                    }
                }
            }.frame(height:min(CGFloat(model.confirmation.count)*39+1,240))
            Divider()
            HStack {
                Button("确认退出",role:.destructive,action:model.confirmQuit).buttonStyle(.bordered).tint(.red)
                Spacer()
                Button("取消",action:model.cancelQuit).keyboardShortcut(.cancelAction)
            }.controlSize(.large)
        }.padding(20)
        .background(scheme == .dark ? Color(nsColor:NSColor(rgb:0x252b38)) : Color.white,
                    in:RoundedRectangle(cornerRadius:16,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(Color.primary.opacity(0.14)))
        .shadow(color:.black.opacity(0.2),radius:16,y:8)
    }
}
